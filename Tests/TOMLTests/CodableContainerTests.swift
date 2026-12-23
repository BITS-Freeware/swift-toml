import Foundation
import XCTest
@testable import TOML

/// Container shapes that synthesized and hand-written `Codable` code uses.
final class CodableContainerTests: XCTestCase {
    private func text<T: Encodable>(_ value: T, _ encoder: TOMLEncoder = TOMLEncoder()) throws -> String {
        String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func assertRoundTrip<T: Codable & Equatable>(_ value: T, file: StaticString = #filePath, line: UInt = #line) throws {
        let data = try TOMLEncoder().encode(value)
        XCTAssertEqual(try TOMLDecoder().decode(T.self, from: data), value, file: file, line: line)
    }

    struct Nothing: Codable, Equatable {}

    struct Empties: Codable, Equatable {
        var list: [Int] = []
        var lists: [[String]] = [[], ["a"], []]
        var map: [String: Int] = [:]
        var nothing = Nothing()
    }

    func testEmptyContainersRoundTrip() throws {
        XCTAssertEqual(try text(Empties()), "list = []\nlists = [[], [\"a\"], []]\nmap = {}\nnothing = {}\n")
        try assertRoundTrip(Empties())
        XCTAssertEqual(try text(Nothing()), "")
        XCTAssertEqual(try text([String: Int]()), "")
    }

    /// Hand-written coding with every kind of nested container.
    struct Nested: Codable, Equatable {
        var x = 1
        var inner = 2
        var list = [3, 4]
        var points = [5, 6]

        enum Keys: String, CodingKey { case x, inner, list, points }
        enum InnerKeys: String, CodingKey { case x }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            x = try c.decode(Int.self, forKey: .x)
            inner = try c.nestedContainer(keyedBy: InnerKeys.self, forKey: .inner).decode(Int.self, forKey: .x)
            var l = try c.nestedUnkeyedContainer(forKey: .list)
            list = []
            while !l.isAtEnd { list.append(try l.decode(Int.self)) }
            var p = try c.nestedUnkeyedContainer(forKey: .points)
            points = []
            while !p.isAtEnd { points.append(try p.nestedContainer(keyedBy: InnerKeys.self).decode(Int.self, forKey: .x)) }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            var n = c.nestedContainer(keyedBy: InnerKeys.self, forKey: .inner)
            var l = c.nestedUnkeyedContainer(forKey: .list)
            var p = c.nestedUnkeyedContainer(forKey: .points)
            // Interleaved writes must all reach the document.
            for (a, b) in zip(list, points) {
                try l.encode(a)
                var point = p.nestedContainer(keyedBy: InnerKeys.self)
                try point.encode(b, forKey: .x)
            }
            try c.encode(x, forKey: .x)
            try n.encode(inner, forKey: .x)
        }
    }

    func testNestedContainersKeepTheirOwnTable() throws {
        XCTAssertEqual(try text(Nested()), "inner = { x = 2 }\nlist = [3, 4]\npoints = [{ x = 5 }, { x = 6 }]\nx = 1\n")
        try assertRoundTrip(Nested())
        var upper = TOMLEncoder()
        upper.keyEncodingStrategy = .convertAllKeysToUppercase
        XCTAssertEqual(try text(Nested(), upper), "INNER = { X = 2 }\nLIST = [3, 4]\nPOINTS = [{ X = 5 }, { X = 6 }]\nX = 1\n")
    }

    class Base: Codable {
        var a = 1
        init() {}
    }

    final class Listed: Base {
        var b = 2
        override init() { super.init() }
        required init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            b = try c.decode(Int.self)
            try super.init(from: c.superDecoder())
            XCTAssertTrue(c.isAtEnd)
        }
        override func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(b)
            try super.encode(to: c.superEncoder())
        }
    }

    func testSuperOfAnArrayIsItsOwnElement() throws {
        let value = Listed()
        value.a = 7
        XCTAssertEqual(try text(["v": value]), "v = [2, { a = 7 }]\n")
        let back = try TOMLDecoder().decode([String: Listed].self, from: Data("v = [2, { a = 7 }]".utf8))
        XCTAssertEqual(back["v"]?.a, 7)
        XCTAssertEqual(back["v"]?.b, 2)
    }

    func testNilIsOmittedFromTablesAndRefusedInArrays() throws {
        XCTAssertEqual(try text(["a": 1, "b": nil] as [String: Int?]), "a = 1\n")
        XCTAssertThrowsError(try text(["a": [1, nil]] as [String: [Int?]]))
    }

    func testURLIsAString() throws {
        let url = URL(string: "https://example.com/a?b=1")!
        XCTAssertEqual(try text(["u": url]), "u = \"https://example.com/a?b=1\"\n")
        try assertRoundTrip(["u": [url]])
        // The table form that 0.1.0 wrote.
        let old = Data("u = { relative = \"https://example.com/a?b=1\" }".utf8)
        XCTAssertEqual(try TOMLDecoder().decode([String: URL].self, from: old), ["u": url])
        XCTAssertThrowsError(try TOMLDecoder().decode([String: URL].self, from: Data("u = \"\"".utf8)))
    }

    func testLargeArraysEncodeQuickly() throws {
        // Copying the array for each element would need minutes here.
        let start = Date()
        try assertRoundTrip(["a": Array(0..<200_000)])
        XCTAssertLessThan(Date().timeIntervalSince(start), 30)
    }

    func testDatesThatFormattersRefuse() throws {
        // Cuba moves its clocks forward at midnight, so 2024-03-10 has no 00:00.
        let havana = try XCTUnwrap(TimeZone(identifier: "America/Havana"))
        let day = try TOMLDateParsing.iso8601(kind: "local-date", string: "2024-03-10", at: "root", timeZone: havana)
        XCTAssertEqual(day.timeIntervalSince1970, 1_710_046_800)
        let leap = try TOMLDecoder().decode([String: Date].self, from: Data("a = 1990-12-31T23:59:60Z\nb = 1990-12-31T15:59:60.5-08:00".utf8))
        XCTAssertEqual(leap["a"]?.timeIntervalSince1970, 662_688_000)
        XCTAssertEqual(leap["b"]?.timeIntervalSince1970, 662_688_000.5)
    }
}
