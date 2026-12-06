import Foundation
import XCTest
@testable import TOML

/// Codable edge cases: integers that do not fit TOML's 64-bit integers,
/// floats that do not fit `Float`, and dates with any number of
/// fractional-second digits.
final class CodableEdgeCaseTests: XCTestCase {
    struct Unsigned: Codable, Equatable {
        var big: UInt64
        var word: UInt
        var small: UInt32
    }

    struct Widths: Codable, Equatable {
        var i8: Int8
        var i16: Int16
        var i32: Int32
        var u8: UInt8
        var u16: UInt16
        var u32: UInt32
        var f: Float
        var list: [Int32]
    }

    func testEveryIntegerWidthEncodes() throws {
        let value = Widths(i8: .min, i16: .min, i32: .min, u8: .max, u16: .max, u32: .max, f: 1.5, list: [1, -2])
        let data = try TOMLEncoder().encode(value)
        XCTAssertEqual(try TOMLDecoder().decode(Widths.self, from: data), value)
        XCTAssertEqual(try TOMLEncoder().encode(["a": Int16(-3)]), Data("a = -3\n".utf8))
    }

    struct Single: Decodable {
        var a: Float
    }

    struct When: Decodable {
        var a: Date
    }

    func testUnsignedIntegersThatFitRoundTrip() throws {
        let value = Unsigned(big: UInt64(Int64.max), word: 7, small: .max)
        let data = try TOMLEncoder().encode(value)
        XCTAssertEqual(try TOMLDecoder().decode(Unsigned.self, from: data), value)
    }

    func testUnsignedIntegersTooBigForTOMLThrowInsteadOfTrapping() {
        XCTAssertThrowsError(try TOMLEncoder().encode(Unsigned(big: .max, word: 0, small: 0)))
        XCTAssertThrowsError(try TOMLEncoder().encode(Unsigned(big: 0, word: .max, small: 0)))
        XCTAssertThrowsError(try TOMLEncoder().encode(["a": UInt64(Int64.max) + 1]))
        XCTAssertThrowsError(try TOMLEncoder().encode(["a": [UInt.max]]))
    }

    func testFloatOutOfRangeForFloatThrows() throws {
        XCTAssertThrowsError(try TOMLDecoder().decode(Single.self, from: Data("a = 1e300".utf8)))
        XCTAssertThrowsError(try TOMLDecoder().decode(Single.self, from: Data("a = -1e300".utf8)))
        XCTAssertEqual(try TOMLDecoder().decode(Single.self, from: Data("a = 1.5".utf8)).a, 1.5)
        XCTAssertEqual(try TOMLDecoder().decode(Single.self, from: Data("a = inf".utf8)).a, .infinity)
        XCTAssertTrue(try TOMLDecoder().decode(Single.self, from: Data("a = nan".utf8)).a.isNaN)
    }

    private func date(_ literal: String) throws -> Date {
        try TOMLDecoder().decode(When.self, from: Data("a = \(literal)".utf8)).a
    }

    func testDatesWithAnyFractionLengthDecode() throws {
        let whole = try date("1979-05-27T07:32:00Z").timeIntervalSince1970
        let cases: [(String, Double)] = [
            ("1979-05-27T07:32:00.6Z", 0.6),
            ("1979-05-27T07:32:00.12Z", 0.12),
            ("1979-05-27T07:32:00.123Z", 0.123),
            ("1979-05-27T07:32:00.123456Z", 0.123),
            ("1979-05-27T07:32:00.123456789Z", 0.123),
            ("1979-05-27T07:32:00.9999999Z", 0.999),
        ]
        for (literal, fraction) in cases {
            XCTAssertEqual(try date(literal).timeIntervalSince1970, whole + fraction, accuracy: 1e-6, literal)
        }
        let offset = try date("1979-05-27T08:32:00.123456789+01:00").timeIntervalSince1970
        XCTAssertEqual(offset, whole + 0.123, accuracy: 1e-6)

        let local = try date("1979-05-27T07:32:00").timeIntervalSince1970
        XCTAssertEqual(try date("1979-05-27T07:32:00.5").timeIntervalSince1970, local + 0.5, accuracy: 1e-6)
        XCTAssertEqual(try date("1979-05-27T07:32:00.123456").timeIntervalSince1970, local + 0.123, accuracy: 1e-6)

        let time = try date("07:32:00").timeIntervalSince1970
        XCTAssertEqual(try date("07:32:00.6").timeIntervalSince1970, time + 0.6, accuracy: 1e-6)
        XCTAssertEqual(try date("07:32:00.123456789").timeIntervalSince1970, time + 0.123, accuracy: 1e-6)
    }
}
