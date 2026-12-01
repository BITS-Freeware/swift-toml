import Foundation
import XCTest
@testable import TOML

/// M5: the encoder harness.
///
/// For each valid toml-test case, feed the expected tagged JSON into the
/// encoder (the same path `toml-test-encoder/main.swift` uses), get TOML out,
/// re-parse that TOML, and confirm it equals the expected value. This is the
/// black-box encoder check: JSON in, TOML out, re-parse matches.
final class ConformanceEncoderTests: XCTestCase {
    private let tolerance = 1e-9

    func testAllValidCasesEncode() throws {
        let root = try conformanceRoot()
        let validRoot = root.appendingPathComponent("valid")
        var failures: [String] = []
        var count = 0

        let files = try ConformanceTableTests.tomlFiles(under: validRoot)
        for url in files {
            let jsonURL = url.deletingPathExtension().appendingPathExtension("json")
            guard FileManager.default.fileExists(atPath: jsonURL.path) else {
                continue
            }
            count += 1
            let jsonData = try Data(contentsOf: jsonURL)
            let name = url.pathComponents.dropFirst(2).joined(separator: "/")

            do {
                let expected = try TaggedJSON.decode(jsonData)
                // Harness input path: tagged JSON -> TOMLValue.
                let value = try TOML.value(fromTaggedJSON: jsonData)
                // Harness output: TOMLValue -> TOML text.
                let toml = try TOML.encode(value)
                // Harness check: re-parse the emitted TOML.
                let reparsed = try TOML.parse(toml)

                if !ConformanceScalarTests.equal(reparsed, expected, tolerance: tolerance) {
                    failures.append("\(name): re-parse of emitted TOML differs from expected")
                }
            } catch {
                failures.append("\(name): \(error)")
            }
        }

        XCTAssertEqual(failures, [], "encoder failures:\n" + failures.joined(separator: "\n"))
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
