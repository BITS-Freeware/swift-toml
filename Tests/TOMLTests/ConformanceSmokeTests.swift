import Foundation
import XCTest
@testable import TOML

final class ConformanceSmokeTests: XCTestCase {
    /// The vendored toml-test 1.0.0 data must be present and complete.
    func testVendoredDataIsComplete() throws {
        let bundle = Bundle.module
        let root = try XCTUnwrap(
            bundle.url(forResource: "toml-test", withExtension: nil, subdirectory: "Conformance")
                ?? bundle.url(forResource: "toml-test", withExtension: nil),
            "vendored toml-test data not found in the test bundle"
        )

        let manifestURL = root.appendingPathComponent("FILES-1.0.0")
        let manifest = try Data(contentsOf: manifestURL)
            .split(separator: 0x0A)
            .map { String(decoding: $0, as: UTF8.self) }
            .filter { !$0.isEmpty }

        XCTAssertEqual(manifest.count, 925, "manifest should list 925 files")

        var tomlCount = 0
        var jsonCount = 0
        for entry in manifest {
            let url = root.appendingPathComponent(entry)
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: url.path),
                "missing vendored file: \(entry)"
            )
            if entry.hasSuffix(".toml") { tomlCount += 1 }
            if entry.hasSuffix(".json") { jsonCount += 1 }
        }
        XCTAssertEqual(tomlCount, 717, "manifest should list 717 .toml files")
        XCTAssertEqual(jsonCount, 208, "manifest should list 208 .json files")
    }
}
