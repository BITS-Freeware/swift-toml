import Foundation
import XCTest
@testable import TOML

/// M5: unit tests for the TOML serializer.
final class EncoderTests: XCTestCase {
    private let tolerance = 1e-9

    // MARK: - Scalars

    func testScalars() throws {
        try assertRoundTrip(.string("hello"))
        try assertRoundTrip(.integer(42))
        try assertRoundTrip(.integer(-17))
        try assertRoundTrip(.float(3.5))
        try assertRoundTrip(.float(-0.25))
        try assertRoundTrip(.float(1.0))
        try assertRoundTrip(.float(.infinity))
        try assertRoundTrip(.float(-.infinity))
        try assertRoundTrip(.float(.nan))
        try assertRoundTrip(.bool(true))
        try assertRoundTrip(.bool(false))
        try assertRoundTrip(.dateTime("1979-05-27T07:32:00Z"))
        try assertRoundTrip(.localDateTime("1979-05-27T07:32:00"))
        try assertRoundTrip(.localDate("1979-05-27"))
        try assertRoundTrip(.localTime("07:32:00"))
    }

    // MARK: - Strings

    func testStringEscapes() throws {
        let s = "line1\nline2\ttab \"quoted\" back\\slash \u{08}\u{0C} \u{7F} \u{1}"
        try assertRoundTrip(.string(s))
        // A string with a lone carriage return must round-trip.
        try assertRoundTrip(.string("a\rb"))
    }

    func testStringOutput() throws {
        let data = try TOML.encode(.table(["s": .string("a\"b\nc")]))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(text, "s = \"a\\\"b\\nc\"\n")
    }

    // MARK: - Keys

    func testKeyQuoting() throws {
        // Bare keys stay bare; anything else is quoted.
        let table: [String: TOMLValue] = [
            "bare": .integer(1),
            "with space": .integer(2),
            "a.b": .integer(3),
            "": .integer(4),
        ]
        let data = try TOML.encode(.table(table))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("bare = 1"), text)
        XCTAssertTrue(text.contains("\"with space\" = 2"), text)
        XCTAssertTrue(text.contains("\"a.b\" = 3"), text)
        XCTAssertTrue(text.contains("\"\" = 4"), text)
        // Round-trips.
        let reparsed = try TOML.parse(data)
        XCTAssertTrue(ConformanceScalarTests.equal(reparsed, .table(table), tolerance: tolerance))
    }

    // MARK: - Tables and arrays

    func testNestedTableAndArray() throws {
        let value = TOMLValue.table([
            "n": .integer(1),
            "arr": .array([.integer(1), .integer(2), .string("x")]),
            "sub": .table([
                "deep": .table(["k": .bool(true)]),
                "list": .array([.table(["a": .integer(1)]), .table(["a": .integer(2)])]),
            ]),
        ])
        try assertRoundTrip(value)
    }

    func testEmptyTableAndArray() throws {
        try assertRoundTrip(.table(["empty": .table([:]), "noarr": .array([])]))
    }

    // MARK: - Top-level

    func testTopLevelMustBeTable() {
        XCTAssertThrowsError(try TOML.encode(.integer(1)))
    }

    // MARK: - Helpers

    private func assertRoundTrip(_ value: TOMLValue) throws {
        let data = try TOML.encode(.table(["v": value]))
        let reparsed = try TOML.parse(data)
        let expected = TOMLValue.table(["v": value])
        XCTAssertTrue(
            ConformanceScalarTests.equal(reparsed, expected, tolerance: tolerance),
            "round-trip failed for \(value); got \(reparsed); text: \(String(decoding: data, as: UTF8.self))"
        )
    }
}
