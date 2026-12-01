import Foundation
import XCTest
@testable import TOML

/// M6: unit tests for `TOMLDecoder` and `TOMLEncoder` (Codable support).
final class CodableTests: XCTestCase {
    // MARK: - Models

    struct Flat: Codable, Equatable {
        var name: String
        var count: Int
        var ratio: Double
        var active: Bool
    }

    struct Inner: Codable, Equatable {
        var x: Int
        var tag: String
    }

    struct Outer: Codable, Equatable {
        var inner: Inner
        var label: String
        var items: [Int]
    }

    struct WithOptional: Codable, Equatable {
        var present: Int
        var maybe: Int?
        var maybeStr: String?
    }

    struct WithDate: Codable, Equatable {
        var when: Date
        var note: String
    }

    struct ArrayOfTables: Codable, Equatable {
        var servers: [Inner]
    }

    private func data(_ text: String) -> Data {
        Data(text.utf8)
    }

    // MARK: - Decoding scalars

    func testDecodeFlatStruct() throws {
        let text = """
        name = "alice"
        count = 7
        ratio = 0.5
        active = true
        """
        let flat = try TOMLDecoder().decode(Flat.self, from: data(text))
        XCTAssertEqual(flat, Flat(name: "alice", count: 7, ratio: 0.5, active: true))
    }

    // MARK: - Nested and arrays

    func testDecodeNestedStruct() throws {
        let text = """
        label = "outer"
        items = [1, 2, 3]
        [inner]
        x = 5
        tag = "t"
        """
        let outer = try TOMLDecoder().decode(Outer.self, from: data(text))
        XCTAssertEqual(outer, Outer(inner: Inner(x: 5, tag: "t"), label: "outer", items: [1, 2, 3]))
    }

    func testDecodeArrayOfTables() throws {
        let text = """
        [[servers]]
        x = 1
        tag = "a"
        [[servers]]
        x = 2
        tag = "b"
        """
        let got = try TOMLDecoder().decode(ArrayOfTables.self, from: data(text))
        XCTAssertEqual(got, ArrayOfTables(servers: [Inner(x: 1, tag: "a"), Inner(x: 2, tag: "b")]))
    }

    // MARK: - Optionals

    func testDecodeOptionalPresent() throws {
        let text = "present = 1\nmaybe = 2\nmaybeStr = \"s\"\n"
        let got = try TOMLDecoder().decode(WithOptional.self, from: data(text))
        XCTAssertEqual(got, WithOptional(present: 1, maybe: 2, maybeStr: "s"))
    }

    func testDecodeOptionalAbsent() throws {
        let text = "present = 1\n"
        let got = try TOMLDecoder().decode(WithOptional.self, from: data(text))
        XCTAssertEqual(got, WithOptional(present: 1, maybe: nil, maybeStr: nil))
    }

    // MARK: - Errors

    func testMissingRequiredKeyThrows() throws {
        let text = "name = \"alice\"\n"
        XCTAssertThrowsError(try TOMLDecoder().decode(Flat.self, from: data(text))) { error in
            XCTAssertTrue(error is TOMLError)
        }
    }

    func testTypeMismatchThrowsClearError() throws {
        // `count` is an Int but the document gives a string.
        let text = """
        name = "alice"
        count = "not-a-number"
        ratio = 0.5
        active = true
        """
        XCTAssertThrowsError(try TOMLDecoder().decode(Flat.self, from: data(text))) { error in
            let message = (error as? TOMLError)?.message ?? ""
            XCTAssertTrue(message.contains("integer"), "expected an integer-mismatch message, got: \(message)")
        }
    }

    func testDecodeWrongContainerThrows() throws {
        // Top-level is a scalar, but we ask for a keyed struct.
        XCTAssertThrowsError(try TOMLDecoder().decode(Flat.self, from: data("v = 1")))
    }

    // MARK: - Dates

    func testDecodeOffsetDateTime() throws {
        let text = "when = 1979-05-27T07:32:00Z\nnote = \"n\"\n"
        let got = try TOMLDecoder().decode(WithDate.self, from: data(text))
        let expected = Date(timeIntervalSince1970: 296_638_320) // 1979-05-27T07:32:00Z
        XCTAssertEqual(got.when.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(got.note, "n")
    }

    func testEncodeDateAsOffsetDateTime() throws {
        let date = Date(timeIntervalSince1970: 296_638_320) // 1979-05-27T07:32:00Z
        let model = WithDate(when: date, note: "n")
        let text = String(decoding: try TOMLEncoder().encode(model), as: UTF8.self)
        XCTAssertTrue(text.contains("1979-05-27T07:32:00Z"), "expected UTC offset date-time, got: \(text)")
    }

    // MARK: - Key strategy

    func testDecodeConvertAllKeysToLowercase() throws {
        // The document uses a mixed-case key; the model uses lowercase.
        let text = "Name = \"alice\"\ncount = 7\nratio = 0.5\nactive = true\n"
        var decoder = TOMLDecoder()
        decoder.keyDecodingStrategy = .convertAllKeysToLowercase
        let flat = try decoder.decode(Flat.self, from: data(text))
        XCTAssertEqual(flat.name, "alice")
    }

    func testEncodeConvertAllKeysToUppercase() throws {
        let flat = Flat(name: "alice", count: 7, ratio: 0.5, active: true)
        var encoder = TOMLEncoder()
        encoder.keyEncodingStrategy = .convertAllKeysToUppercase
        let text = String(decoding: try encoder.encode(flat), as: UTF8.self)
        XCTAssertTrue(text.contains("NAME = \"alice\""), text)
        XCTAssertTrue(text.contains("COUNT = 7"), text)
    }

    func testEncodeDateCustomStrategy() throws {
        let date = Date(timeIntervalSince1970: 296_638_320) // 1979-05-27T07:32:00Z
        let model = WithDate(when: date, note: "n")
        var encoder = TOMLEncoder()
        encoder.dateEncodingStrategy = .custom { d in
            "custom-\(Int(d.timeIntervalSince1970))"
        }
        let text = String(decoding: try encoder.encode(model), as: UTF8.self)
        XCTAssertTrue(text.contains("when = \"custom-296638320\""), text)
    }

    // MARK: - Encoding

    func testEncodeFlatStruct() throws {
        let flat = Flat(name: "alice", count: 7, ratio: 0.5, active: true)
        let text = String(decoding: try TOMLEncoder().encode(flat), as: UTF8.self)
        XCTAssertTrue(text.contains("name = \"alice\""), text)
        XCTAssertTrue(text.contains("count = 7"), text)
        XCTAssertTrue(text.contains("ratio = 0.5"), text)
        XCTAssertTrue(text.contains("active = true"), text)
    }

    func testEncodeNestedAndRoundTrip() throws {
        let outer = Outer(inner: Inner(x: 5, tag: "t"), label: "outer", items: [1, 2, 3])
        let data = try TOMLEncoder().encode(outer)
        let text = String(decoding: data, as: UTF8.self)
        // Nested table is emitted inline (ADR 0001).
        XCTAssertTrue(text.contains("inner = {"), "expected an inline inner table, got: \(text)")
        // Round-trips back to the same value.
        let decoded = try TOMLDecoder().decode(Outer.self, from: data)
        XCTAssertEqual(decoded, outer)
    }

    func testEncodeArrayOfTablesRoundTrip() throws {
        let model = ArrayOfTables(servers: [Inner(x: 1, tag: "a"), Inner(x: 2, tag: "b")])
        let data = try TOMLEncoder().encode(model)
        let decoded = try TOMLDecoder().decode(ArrayOfTables.self, from: data)
        XCTAssertEqual(decoded, model)
    }

    func testEncodeOptionalAbsentOmitsKey() throws {
        let model = WithOptional(present: 1, maybe: nil, maybeStr: nil)
        let text = String(decoding: try TOMLEncoder().encode(model), as: UTF8.self)
        XCTAssertFalse(text.contains("maybe"), "nil optionals must be omitted, got: \(text)")
        XCTAssertTrue(text.contains("present = 1"), text)
    }

    // MARK: - Full round-trip

    func testFullRoundTrip() throws {
        let original = Outer(inner: Inner(x: 42, tag: "deep"), label: "root", items: [1, 2, 3])
        let data = try TOMLEncoder().encode(original)
        let decoded = try TOMLDecoder().decode(Outer.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
