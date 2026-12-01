import Foundation
import XCTest
@testable import TOML

/// Runs every `invalid` toml-test case (M4) and asserts the parser rejects
/// each one with a `TOMLError`.
final class ConformanceInvalidTests: XCTestCase {
    func testAllInvalidCasesAreRejected() throws {
        let root = try conformanceRoot()
        let invalidRoot = root.appendingPathComponent("invalid")
        var failures: [String] = []
        var count = 0

        let files = try Self.tomlFiles(under: invalidRoot)
        for url in files {
            count += 1
            let tomlData = try Data(contentsOf: url)
            let name = url.pathComponents.dropFirst(2).joined(separator: "/")
            do {
                _ = try TOML.parse(tomlData)
                failures.append("\(name): parsed successfully (should have thrown)")
            } catch let error as TOMLError {
                // Rejected with a clear error and position — correct.
                _ = error
            } catch {
                failures.append("\(name): threw non-TOMLError: \(error)")
            }
        }

        XCTAssertEqual(failures, [], "invalid conformance failures:\n" + failures.joined(separator: "\n"))
        XCTAssertGreaterThanOrEqual(count, 500, "expected at least 500 invalid cases, found \(count)")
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
