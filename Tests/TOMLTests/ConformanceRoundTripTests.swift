import Foundation
import XCTest
@testable import TOML

/// M5: the serializer round-trips every valid toml-test case.
///
/// For each valid `.toml` file: parse it, serialize the result, parse the
/// serialization again, and compare the two values. The re-parsed value must
/// equal the original parse (and the expected tagged JSON).
final class ConformanceRoundTripTests: XCTestCase {
    private let tolerance = 1e-9

    func testAllValidCasesRoundTrip() throws {
        let root = try conformanceRoot()
        let validRoot = root.appendingPathComponent("valid")
        var failures: [String] = []
        var count = 0

        let files = try ConformanceTableTests.tomlFiles(under: validRoot)
        for url in files {
            let jsonURL = url.deletingPathExtension().appendingPathExtension("json")
            guard FileManager.default.fileExists(atPath: jsonURL.path) else {
                XCTFail("missing expected JSON for \(url.lastPathComponent)")
                continue
            }
            count += 1
            let tomlData = try Data(contentsOf: url)
            let jsonData = try Data(contentsOf: jsonURL)
            let name = url.pathComponents.dropFirst(2).joined(separator: "/")

            do {
                let parsed = try TOML.parse(tomlData)
                let expected = try TaggedJSON.decode(jsonData)
                let serialized = try TOML.encode(parsed)
                let reparsed = try TOML.parse(serialized)

                if !ConformanceScalarTests.equal(reparsed, parsed, tolerance: tolerance) {
                    failures.append("\(name): re-parse differs from parse")
                }
                if !ConformanceScalarTests.equal(reparsed, expected, tolerance: tolerance) {
                    failures.append("\(name): re-parse differs from expected JSON")
                }
            } catch {
                failures.append("\(name): \(error)")
            }
        }

        XCTAssertEqual(failures, [], "round-trip failures:\n" + failures.joined(separator: "\n"))
        XCTAssertGreaterThanOrEqual(count, 200, "expected at least 200 valid cases, found \(count)")
    }

    // MARK: - Helpers

    private func conformanceRoot() throws -> URL {
        let bundle = Bundle.module
        let root = try XCTUnwrap(
            bundle.url(forResource: "toml-test", withExtension: nil, subdirectory: "Conformance")
                ?? bundle.url(forResource: "toml-test", withExtension: nil),
            "vendored toml-test data not found"
        )
        return root
    }
}
