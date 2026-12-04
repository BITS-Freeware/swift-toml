import Foundation
import XCTest
@testable import TOML

/// Regression tests for inputs that used to crash the process or lose data.
final class HostileInputTests: XCTestCase {
    private func parse(_ text: String, maxDepth: Int = TOML.defaultMaxDepth) throws -> TOMLValue {
        try TOML.parse(Data(text.utf8), maxDepth: maxDepth)
    }

    private func assertLimit(_ text: String, maxDepth: Int = TOML.defaultMaxDepth,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try parse(text, maxDepth: maxDepth), file: file, line: line) { error in
            XCTAssertEqual((error as? TOMLError)?.kind, .limitExceeded, file: file, line: line)
        }
    }

    // MARK: - Nesting depth

    func testDeeplyNestedArraysThrow() {
        assertLimit("a=" + String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000))
    }

    func testDeeplyNestedInlineTablesThrow() {
        assertLimit("a=" + String(repeating: "{a=", count: 100_000) + "1" + String(repeating: "}", count: 100_000))
    }

    func testHugeDottedHeaderThrows() {
        assertLimit("[" + Array(repeating: "a", count: 50_000).joined(separator: ".") + "]")
        assertLimit("[[" + Array(repeating: "a", count: 50_000).joined(separator: ".") + "]]")
    }

    func testHugeDottedKeyThrows() {
        assertLimit(Array(repeating: "a", count: 50_000).joined(separator: ".") + " = 1")
    }

    func testNestingAtLimitIsAcceptedAndOneOverIsRejected() throws {
        let n = 64
        let ok = "a=" + String(repeating: "[", count: n) + String(repeating: "]", count: n)
        _ = try parse(ok, maxDepth: n)
        let over = "a=" + String(repeating: "[", count: n + 1) + String(repeating: "]", count: n + 1)
        assertLimit(over, maxDepth: n)
    }

    func testDottedKeyPartsCountTowardsDepthInsideInlineTables() {
        // Each level has several key parts; the product must still be bounded.
        let level = "a.a.a.a.a.a.a.a.a.a = "
        let n = 40
        let text = "x = " + String(repeating: "{ " + level, count: n) + "1" + String(repeating: " }", count: n)
        assertLimit(text, maxDepth: 100)
    }

    /// Builds `[[a]]`, `[[a.a]]`, ... `levels` deep. Each level nests an
    /// array and a table, so the value tree is `2 * levels` deep.
    private func arrayOfTablesChain(_ levels: Int) -> String {
        var doc = ""
        var key: [String] = []
        for _ in 0..<levels {
            key.append("a")
            doc += "[[" + key.joined(separator: ".") + "]]\n"
        }
        return doc
    }

    func testArraysOfTablesCountTowardsDepth() throws {
        // Within the limit: parses, and the result encodes at the same limit.
        let ok = try parse(arrayOfTablesChain(TOML.defaultMaxDepth / 2))
        XCTAssertEqual(try TOML.parse(TOML.encode(ok)), ok)
        _ = try TOML.taggedJSON(ok)
        // One table level more is one level too deep for the encoder, so the
        // parser must reject it too.
        assertLimit(arrayOfTablesChain(TOML.defaultMaxDepth / 2) + "[a" + String(repeating: ".a", count: TOML.defaultMaxDepth / 2 - 1) + ".b]")
        assertLimit(arrayOfTablesChain(200))
    }

    func testSmallLimitsCountDottedKeysLikeTables() throws {
        // A dotted key of n parts nests its value n - 1 tables deep, the
        // same as the equivalent inline tables.
        XCTAssertEqual(try parse("a = 1", maxDepth: 0), .table(["a": .integer(1)]))
        assertLimit("a.b = 1", maxDepth: 0)
        assertLimit("a = {}", maxDepth: 0)
        assertLimit("[a]", maxDepth: 0)
        XCTAssertEqual(try parse("a.b = 1", maxDepth: 1), try parse("a = { b = 1 }", maxDepth: 1))
        assertLimit("a.b.c = 1", maxDepth: 1)
        assertLimit("a = { b = { c = 1 } }", maxDepth: 1)
        XCTAssertNoThrow(try parse("[a]\nb = 1", maxDepth: 1))
        assertLimit("[a]\nb.c = 1", maxDepth: 1)
        XCTAssertNoThrow(try parse("[a.b]\nc = [1]", maxDepth: Int.max))
        XCTAssertNoThrow(try TOML.encode(.table(["a": .integer(1)]), maxDepth: 0))
        let tenParts = Array(repeating: "k", count: 10).joined(separator: ".") + " = 1"
        XCTAssertNoThrow(try parse(tenParts, maxDepth: 9))
        assertLimit(tenParts, maxDepth: 8)
    }

    func testNestingAttackFailsFast() {
        let start = Date()
        assertLimit("a=" + String(repeating: "[", count: 1_000_000))
        assertLimit(String(repeating: "a.", count: 500_000) + "a = 1")
        XCTAssertLessThan(Date().timeIntervalSince(start), 10, "a megabyte of nesting should fail fast")
    }

    func testDefaultLimitStillAllowsReasonableNesting() throws {
        let n = 100
        _ = try parse("a=" + String(repeating: "[", count: n) + String(repeating: "]", count: n))
    }

    func testEncoderRejectsDeepValue() {
        var value = TOMLValue.integer(1)
        for _ in 0..<(TOML.defaultMaxDepth + 10) { value = .array([value]) }
        XCTAssertThrowsError(try TOML.encode(.table(["a": value]))) { error in
            XCTAssertEqual((error as? TOMLError)?.kind, .limitExceeded)
        }
        var tables = TOMLValue.integer(1)
        for _ in 0..<(TOML.defaultMaxDepth + 10) { tables = .table(["a": tables]) }
        XCTAssertThrowsError(try TOML.encode(tables))
    }

    func testTaggedJSONRejectsDeepDocument() {
        let n = TOML.defaultMaxDepth + 10
        let json = String(repeating: "[", count: n) + String(repeating: "]", count: n)
        XCTAssertThrowsError(try TOML.value(fromTaggedJSON: Data(json.utf8))) { error in
            XCTAssertEqual((error as? TOMLError)?.kind, .limitExceeded)
        }
        // The document root does not count, as in the serializer.
        let m = TOML.defaultMaxDepth
        let atLimit = "{\"a\":" + String(repeating: "[", count: m) + String(repeating: "]", count: m) + "}"
        let value = try? TOML.value(fromTaggedJSON: Data(atLimit.utf8))
        XCTAssertNotNil(value)
        if let value { XCTAssertNoThrow(try TOML.encode(value)) }
        let over = "{\"a\":" + String(repeating: "[", count: m + 1) + String(repeating: "]", count: m + 1) + "}"
        XCTAssertThrowsError(try TOML.value(fromTaggedJSON: Data(over.utf8))) { error in
            XCTAssertEqual((error as? TOMLError)?.kind, .limitExceeded)
        }
    }

    // MARK: - Data fidelity

    func testFractionalSecondsKeepFullPrecision() throws {
        let v = try parse("a=1979-05-27T07:32:00.123456789Z\nb=07:32:00.6\nc=1979-05-27T07:32:00.5")
        XCTAssertEqual(v, .table([
            "a": .dateTime("1979-05-27T07:32:00.123456789Z"),
            "b": .localTime("07:32:00.6"),
            "c": .localDateTime("1979-05-27T07:32:00.5"),
        ]))
        let again = try TOML.parse(TOML.encode(v))
        XCTAssertEqual(again, v)
    }

    func testNegativeZeroSurvivesEncoding() throws {
        let text = String(decoding: try TOML.encode(.table(["a": .float(-0.0)])), as: UTF8.self)
        XCTAssertEqual(text, "a = -0.0\n")
        guard case .table(let t) = try TOML.parse(Data(text.utf8)), case .float(let f)? = t["a"] else {
            return XCTFail("not a float")
        }
        XCTAssertEqual(f.sign, .minus)
        XCTAssertEqual(TOMLSerializer.encodeFloat(0.0), "0.0")
    }

    func testOutOfRangeFloatsAreRejected() {
        XCTAssertThrowsError(try parse("a=1e400"))
        XCTAssertThrowsError(try parse("a=-1e400"))
        XCTAssertThrowsError(try parse("a=1.7976931348623159e308"))
        XCTAssertNoThrow(try parse("a=0e-400"))
        XCTAssertNoThrow(try parse("a=0.0"))
        XCTAssertNoThrow(try parse("a=inf"))
    }

    private func float(_ text: String) throws -> Double? {
        guard case .table(let t) = try parse("a=" + text), case .float(let f)? = t["a"] else { return nil }
        return f
    }

    /// TOML floats are IEEE 754 binary64, whose decimal conversion rounds a
    /// literal too small to represent to the nearest double: a subnormal
    /// or a zero of the same sign. Only overflow to infinity is rejected.
    func testTinyFloatsRoundToNearestDouble() throws {
        XCTAssertEqual(try float("1.7976931348623157e308"), .greatestFiniteMagnitude)
        XCTAssertEqual(try float("2.2250738585072014e-308"), .leastNormalMagnitude)
        XCTAssertEqual(try float("5e-324"), .leastNonzeroMagnitude)
        XCTAssertEqual(try float("4.9406564584124654e-324"), .leastNonzeroMagnitude)
        XCTAssertEqual(try float("2.5e-324"), .leastNonzeroMagnitude)
        XCTAssertEqual(try float("1e-310"), Double("1e-310"))
        let zero = try XCTUnwrap(try float("1e-400"))
        XCTAssertEqual(zero, 0)
        XCTAssertEqual(zero.sign, .plus)
        let negativeZero = try XCTUnwrap(try float("-1e-400"))
        XCTAssertEqual(negativeZero, 0)
        XCTAssertEqual(negativeZero.sign, .minus)
        XCTAssertEqual(try float("2.4e-324"), 0)
    }

    func testOffsetHour24IsRejected() {
        XCTAssertThrowsError(try parse("a=1979-05-27T07:32:00+24:00"))
        XCTAssertThrowsError(try parse("a=1979-05-27T07:32:00-24:59"))
        XCTAssertThrowsError(try parse("a=1979-05-27T07:32:00+24:59"))
        XCTAssertThrowsError(try parse("a=1979-05-27T07:32:00+23:60"))
        XCTAssertNoThrow(try parse("a=1979-05-27T07:32:00+23:59"))
    }

    func testNonASCIIDigitsAreRejected() {
        XCTAssertThrowsError(try parse("a=١٢٣"))
        XCTAssertThrowsError(try parse("a=1.٥"))
        XCTAssertThrowsError(try parse("a=0xＡＢ"))
        XCTAssertThrowsError(try parse("a=1979-05-27T07:32:00.٥Z"))
    }

    func testRadixDigitsAreChecked() {
        XCTAssertEqual(try parse("a=0xDEADbeef"), .table(["a": .integer(0xDEADBEEF)]))
        XCTAssertThrowsError(try parse("a=0o8"))
        XCTAssertThrowsError(try parse("a=0b2"))
        XCTAssertThrowsError(try parse("a=0xG"))
    }

    func testEmptyInlineTableEncodesCompactly() throws {
        let text = String(decoding: try TOML.encode(.table(["a": .table([:])])), as: UTF8.self)
        XCTAssertEqual(text, "a = {}\n")
        XCTAssertEqual(try TOML.parse(Data(text.utf8)), .table(["a": .table([:])]))
    }

    func testEncoderRefusesInvalidDateTimeText() {
        let bad: [TOMLValue] = [
            .localDate("2024-01-01\n[injected]\nx = 1"),
            .dateTime("not a date"),
            .dateTime("1979-05-27T07:32:00"),
            .localDateTime("1979-05-27T07:32:00Z"),
            .localDate("07:32:00"),
            .localTime("25:00:00"),
            .localTime("07:32:00.5 # x"),
            .dateTime("10000-01-01T00:00:00Z"),
        ]
        for value in bad {
            XCTAssertThrowsError(try TOML.encode(.table(["a": value])), "\(value)")
        }
    }

    func testEncoderWritesDateTimesInCanonicalForm() throws {
        let text = String(decoding: try TOML.encode(.table([
            "a": .dateTime("1979-05-27 07:32:00.25z"),
            "b": .localTime("07:32:00.123456"),
        ])), as: UTF8.self)
        XCTAssertEqual(text, "a = 1979-05-27T07:32:00.25Z\nb = 07:32:00.123456\n")
    }

    func testSignedFloatsWithExplicitExponentSign() throws {
        XCTAssertEqual(try float("-1e+5"), -1e5)
        XCTAssertEqual(try float("+1.5E+5"), 1.5e5)
        XCTAssertEqual(try float("-2E-2"), -2e-2)
        XCTAssertEqual(try parse("a = [-1e+5, +2e+0]"), .table(["a": .array([.float(-1e5), .float(2)])]))
        XCTAssertThrowsError(try parse("a = -1e+"))
        XCTAssertThrowsError(try parse("a = -1e++5"))
        XCTAssertThrowsError(try parse("a = -e+5"))
        // The encoder writes large negative floats this way.
        let big = TOMLValue.table(["a": .float(-1.5e300)])
        XCTAssertEqual(try TOML.parse(TOML.encode(big)), big)
    }

    func testTaggedJSONKeepsNegativeZeroAndByteOrderMarks() throws {
        let value = TOMLValue.table(["\u{FEFF}k": .string("\u{FEFF}v"), "z": .float(-0.0)])
        let json = try TOML.taggedJSON(value)
        XCTAssertTrue(json.contains(#"{"type":"float","value":"-0"}"#), json)
        let back = try TOML.value(fromTaggedJSON: Data(json.utf8))
        XCTAssertEqual(back, value)
        guard case .table(let t) = back, case .float(let z)? = t["z"] else { return XCTFail("no float") }
        XCTAssertEqual(z.sign, .minus)
        // A raw byte order mark inside a JSON string is part of the string.
        let raw = Data(#"{"k":{"type":"string","value":""#.utf8) + Data([0xEF, 0xBB, 0xBF]) + Data(#"v"}}"#.utf8)
        XCTAssertEqual(try TOML.value(fromTaggedJSON: raw), .table(["k": .string("\u{FEFF}v")]))
        XCTAssertThrowsError(try TOML.value(fromTaggedJSON: Data(#"{"k":{"type":"float","value":"x"}}"#.utf8)))
    }

    func testTaggedJSONByteOrderMarkEscapesAndStandInCollisions() throws {
        // Foundation on Apple platforms drops U+FEFF at the start of a JSON
        // string even when it is escaped, so the decoder must not rely on it.
        let escaped = Data(#"{"\uFEFFk":{"type":"string","value":"\ufeffv"}}"#.utf8)
        XCTAssertEqual(try TOML.value(fromTaggedJSON: escaped), .table(["\u{FEFF}k": .string("\u{FEFF}v")]))
        // An escaped backslash before "ufeff" is plain text.
        let notEscape = Data(#"{"k":{"type":"string","value":"\\ufeff"}}"#.utf8)
        XCTAssertEqual(try TOML.value(fromTaggedJSON: notEscape), .table(["k": .string(#"\ufeff"#)]))
        // Input that already holds the first private-use stand-in keeps it.
        let both = TOMLValue.table(["k": .string("\u{F0000}\u{FEFF}\u{F0001}"), "\u{FEFF}": .string("\u{FEFF}")])
        XCTAssertEqual(try TOML.value(fromTaggedJSON: Data(TOML.taggedJSON(both).utf8)), both)
        // The encoder escapes U+FEFF and control characters and sorts keys.
        let json = try TOML.taggedJSON(.table(["b": .string("\u{FEFF}\u{1}/"), "a": .bool(true)]))
        XCTAssertEqual(json, #"{"a":{"type":"bool","value":true},"b":{"type":"string","value":"\ufeff\u0001/"}}"#)
    }

    func testParseAndEncodeStillWorkAsFunctionValues() throws {
        // Source compatibility with 0.1.0, where neither took a limit.
        let parse: (Data) throws -> TOMLValue = TOML.parse
        let encode: (TOMLValue) throws -> Data = TOML.encode
        XCTAssertEqual(try parse(encode(.table(["a": .integer(1)]))), .table(["a": .integer(1)]))
    }

    func testErrorKindDefaultsToSyntax() {
        XCTAssertThrowsError(try parse("a=")) { error in
            XCTAssertEqual((error as? TOMLError)?.kind, .syntax)
        }
    }
}
