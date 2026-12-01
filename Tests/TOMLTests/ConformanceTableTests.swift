import Foundation
import XCTest
@testable import TOML

/// Runs every `valid` toml-test case (M3: tables and arrays) through the
/// parser and compares the result against the expected tagged JSON.
final class ConformanceTableTests: XCTestCase {
    private let tolerance = 1e-9

    func testAllValidCases() throws {
        let root = try conformanceRoot()
        let validRoot = root.appendingPathComponent("valid")
        var failures: [String] = []
        var count = 0

        let files = try Self.tomlFiles(under: validRoot)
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
                if !ConformanceScalarTests.equal(parsed, expected, tolerance: tolerance) {
                    failures.append("\(name): mismatch")
                }
            } catch {
                failures.append("\(name): \(error)")
            }
        }

        XCTAssertEqual(failures, [], "valid conformance failures:\n" + failures.joined(separator: "\n"))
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

    /// Recursively collects all `.toml` files under a directory.
    static func tomlFiles(under dir: URL) throws -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var result: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "toml" {
            result.append(url)
        }
        return result.sorted { $0.path < $1.path }
    }
}
