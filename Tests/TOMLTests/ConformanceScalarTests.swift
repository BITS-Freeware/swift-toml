import Foundation
import XCTest
@testable import TOML

/// Runs every `valid` toml-test case for scalar values (M2) through the
/// parser and compares the result against the expected tagged JSON.
final class ConformanceScalarTests: XCTestCase {
    /// Relative directories (under the vendored toml-test root) that hold the
    /// M2 scalar-value cases.
    private let scalarDirs = [
        "valid/integer",
        "valid/float",
        "valid/bool",
        "valid/string",
        "valid/datetime",
    ]

    /// Relative directories (under the vendored toml-test root) that hold the
    /// M2 scalar-value cases.
    private let tolerance = 1e-9

    func testAllScalarCases() throws {
        let root = try conformanceRoot()
        var failures: [String] = []
        var count = 0

        for dir in scalarDirs {
            let dirURL = root.appendingPathComponent(dir)
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dirURL, includingPropertiesForKeys: nil
            ) else {
                XCTFail("missing conformance dir: \(dir)")
                continue
            }
            for url in files where url.pathExtension == "toml" {
                let jsonURL = url.deletingPathExtension().appendingPathExtension("json")
                guard FileManager.default.fileExists(atPath: jsonURL.path) else {
                    XCTFail("missing expected JSON for \(url.lastPathComponent)")
                    continue
                }
                count += 1
                let tomlData = try Data(contentsOf: url)
                let jsonData = try Data(contentsOf: jsonURL)
                let name = "\(dir)/\(url.lastPathComponent)"

                do {
                    let parsed = try TOML.parse(tomlData)
                    let expected = try TaggedJSON.decode(jsonData)
                    if !Self.equal(parsed, expected, tolerance: tolerance) {
                        failures.append("\(name): mismatch")
                    }
                } catch {
                    failures.append("\(name): \(error)")
                }
            }
        }

        XCTAssertEqual(failures, [], "scalar conformance failures:\n" + failures.joined(separator: "\n"))
        XCTAssertGreaterThanOrEqual(count, 40, "expected at least 40 scalar cases, found \(count)")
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

    /// Deep equality with a tolerance for floats.
    static func equal(_ a: TOMLValue, _ b: TOMLValue, tolerance: Double) -> Bool {
        switch (a, b) {
        case (.string(let x), .string(let y)): return x == y
        case (.integer(let x), .integer(let y)): return x == y
        case (.float(let x), .float(let y)):
            if x.isNaN && y.isNaN { return true }
            if x.isInfinite && y.isInfinite { return x.sign == y.sign }
            return abs(x - y) <= tolerance
        case (.bool(let x), .bool(let y)): return x == y
        case (.dateTime(let x), .dateTime(let y)): return normalizeFraction(x) == normalizeFraction(y)
        case (.localDateTime(let x), .localDateTime(let y)): return normalizeFraction(x) == normalizeFraction(y)
        case (.localDate(let x), .localDate(let y)): return x == y
        case (.localTime(let x), .localTime(let y)): return normalizeFraction(x) == normalizeFraction(y)
        case (.array(let x), .array(let y)):
            guard x.count == y.count else { return false }
            return zip(x, y).allSatisfy { equal($0, $1, tolerance: tolerance) }
        case (.table(let x), .table(let y)):
            guard x.count == y.count else { return false }
            for (k, v) in x {
                guard let w = y[k] else { return false }
                if !equal(v, w, tolerance: tolerance) { return false }
            }
            return true
        default:
            return false
        }
    }

    /// Pads or truncates fractional seconds to three digits, the precision
    /// at which the toml-test suite compares datetimes. The library itself
    /// keeps full precision.
    static func normalizeFraction(_ text: String) -> String {
        guard let dot = text.firstIndex(of: ".") else { return text }
        var end = text.index(after: dot)
        while end < text.endIndex, text[end].isASCII, text[end].isNumber { end = text.index(after: end) }
        var digits = String(text[text.index(after: dot)..<end].prefix(3))
        while digits.count < 3 { digits += "0" }
        return String(text[..<dot]) + "." + digits + String(text[end...])
    }
}
