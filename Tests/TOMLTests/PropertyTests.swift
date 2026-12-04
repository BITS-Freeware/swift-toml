import Foundation
import XCTest
@testable import TOML

/// Seeded property checks over random values and documents.
///
/// For each random value `x` (strings with any Unicode scalar, every
/// `Int64`, any `Double` bit pattern, every date/time form, mixed arrays,
/// nested tables):
///
/// - `parse(encode(x)) == x`, with floats compared bit for bit;
/// - `encode` is stable: encoding the re-parsed value gives the same bytes;
/// - the tagged-JSON codec round-trips `x`;
/// - an independent writer (`PropertyDocumentWriter`) renders `x` with other
///   TOML syntax (headers, arrays of tables, dotted keys, literal and
///   multi-line strings, radix integers, underscores, comments), and the
///   parser reads it back as `x`;
/// - prepending a second definition of any top-level key is rejected.
final class PropertyTests: XCTestCase {
    typealias RNG = RoundTripFuzzTests.SplitMix64

    func testRandomValuesRoundTrip() throws {
        for seed in 0..<150 {
            var rng = RNG(seed: 0x70D1 &+ UInt64(seed))
            let value = PropertyValues.root(&rng)
            try checkRoundTrips(value, seed: seed)
            try checkAlternativeSyntax(value, rng: &rng, seed: seed)
        }
    }

    func testRandomNestingUpToTheLimit() throws {
        var rng = RNG(seed: 0xDEE9)
        for round in 0..<12 {
            let depth = round == 0 ? TOML.defaultMaxDepth : 1 + rng.int(TOML.defaultMaxDepth)
            var value = PropertyValues.scalar(&rng)
            for _ in 0..<depth {
                value = rng.int(2) == 0 ? .array([value]) : .table([PropertyValues.key(&rng): value])
            }
            try checkRoundTrips(.table(["k": value]), seed: round)
            // Wrapped until one level past the limit, it must be refused.
            for _ in depth..<TOML.defaultMaxDepth { value = .array([value]) }
            let atLimit = TOMLValue.table(["k": value])
            XCTAssertEqual(try TOML.parse(TOML.encode(atLimit)), atLimit)
            let tooDeep = TOMLValue.table(["k": .array([value])])
            XCTAssertThrowsError(try TOML.encode(tooDeep))
            XCTAssertThrowsError(try TOML.taggedJSON(tooDeep))
            let text = try TOML.encode(tooDeep, maxDepth: TOML.defaultMaxDepth + 1)
            XCTAssertThrowsError(try TOML.parse(text))
        }
    }

    private func checkRoundTrips(_ value: TOMLValue, seed: Int) throws {
        let encoded = try TOML.encode(value)
        let reparsed: TOMLValue
        do {
            reparsed = try TOML.parse(encoded)
        } catch {
            return XCTFail("seed \(seed): encoder output does not parse: \(error)\n"
                           + String(decoding: encoded, as: UTF8.self))
        }
        XCTAssertTrue(PropertyValues.same(reparsed, value), "seed \(seed): parse(encode(x)) != x")
        XCTAssertEqual(try TOML.encode(reparsed), encoded, "seed \(seed): encoding is not stable")
        let json = try TOML.taggedJSON(value)
        let back = try TOML.value(fromTaggedJSON: Data(json.utf8))
        XCTAssertTrue(PropertyValues.same(back, value), "seed \(seed): tagged JSON round trip differs")
    }

    private func checkAlternativeSyntax(_ value: TOMLValue, rng: inout RNG, seed: Int) throws {
        guard case .table(let root) = value else { return }
        var writer = PropertyDocumentWriter(rng: rng)
        let text = writer.document(root)
        rng = writer.rng
        do {
            let parsed = try TOML.parse(Data(text.utf8))
            XCTAssertTrue(PropertyValues.same(parsed, value), "seed \(seed): alternative syntax differs:\n\(text)")
        } catch {
            XCTFail("seed \(seed): alternative syntax rejected: \(error)\n\(text)")
        }
        if let key = root.keys.sorted().first {
            let duplicate = writer.key(key) + " = 1\n" + text
            XCTAssertThrowsError(try TOML.parse(Data(duplicate.utf8)), "seed \(seed): duplicate key accepted")
        }
    }
}

/// Random values and a comparison that treats floats bit for bit.
enum PropertyValues {
    typealias RNG = RoundTripFuzzTests.SplitMix64

    static func root(_ rng: inout RNG) -> TOMLValue {
        var table: [String: TOMLValue] = [:]
        for _ in 0..<(1 + rng.int(7)) { table[key(&rng)] = value(&rng, depth: 1) }
        return .table(table)
    }

    static func value(_ rng: inout RNG, depth: Int) -> TOMLValue {
        guard depth < 5 else { return scalar(&rng) }
        switch rng.int(8) {
        case 0:
            return .array((0..<rng.int(4)).map { _ in value(&rng, depth: depth + 1) })
        case 1:
            // An array of tables, which the document writer may emit as [[..]].
            return .array((0..<(1 + rng.int(3))).map { _ in table(&rng, depth: depth + 1) })
        case 2, 3:
            return table(&rng, depth: depth)
        default:
            return scalar(&rng)
        }
    }

    static func table(_ rng: inout RNG, depth: Int) -> TOMLValue {
        var t: [String: TOMLValue] = [:]
        for _ in 0..<rng.int(4) { t[key(&rng)] = value(&rng, depth: depth + 1) }
        return .table(t)
    }

    static func key(_ rng: inout RNG) -> String {
        switch rng.int(4) {
        case 0, 1:
            let bare = Array("abcxyzABC019_-")
            return String((0..<(1 + rng.int(6))).map { _ in rng.pick(bare) })
        case 2: return rng.int(8) == 0 ? "" : text(&rng, maxLength: 6)
        default: return rng.pick(["a.b", "1.5", "true", "inf", "x y", "é", "key\"q", "'", "#"])
        }
    }

    /// Scalars a TOML string may hold, weighted towards the awkward ones.
    private static let pool: [Unicode.Scalar] = Array("az AZ09\"'\\#=[]{}.,\t\n\r".unicodeScalars)
        + [0x00, 0x01, 0x08, 0x0C, 0x1B, 0x1F, 0x7F, 0x80, 0x9F, 0xE9, 0x301, 0x5D0, 0x0661,
           0x2028, 0x4E2D, 0xFEFF, 0xFFFD, 0xFFFF, 0x1F600, 0x10FFFF].map { Unicode.Scalar($0)! }

    static func text(_ rng: inout RNG, maxLength: Int) -> String {
        var s = String.UnicodeScalarView()
        for _ in 0..<rng.int(maxLength + 1) {
            if rng.int(4) == 0 {
                let v = UInt32(rng.int(0x110000))
                s.append(Unicode.Scalar(v) ?? "?")
            } else {
                s.append(rng.pick(pool))
            }
        }
        return String(s)
    }

    static func scalar(_ rng: inout RNG) -> TOMLValue {
        switch rng.int(9) {
        case 0: return .string(text(&rng, maxLength: 12))
        case 1: return .integer(Int64(bitPattern: rng.next()))
        case 2: return .integer(rng.pick([0, 1, -1, .max, .min, 7, -1000]))
        case 3: return .float(Double(bitPattern: rng.next()))
        case 4: return .float(rng.pick([0.0, -0.0, .infinity, -.infinity, .nan, .leastNonzeroMagnitude,
                                         -.leastNormalMagnitude, .greatestFiniteMagnitude, 1e15, 0.1, -2.5]))
        case 5: return .bool(rng.int(2) == 0)
        case 6: return .dateTime(date(&rng) + "T" + time(&rng) + offset(&rng))
        case 7: return .localDateTime(date(&rng) + "T" + time(&rng))
        default: return rng.int(2) == 0 ? .localDate(date(&rng)) : .localTime(time(&rng))
        }
    }

    private static func pad(_ n: Int, _ width: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }

    static func date(_ rng: inout RNG) -> String {
        let year = rng.int(10_000)
        let month = 1 + rng.int(12)
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
        return pad(year, 4) + "-" + pad(month, 2) + "-" + pad(1 + rng.int(days), 2)
    }

    static func time(_ rng: inout RNG) -> String {
        var s = pad(rng.int(24), 2) + ":" + pad(rng.int(60), 2) + ":" + pad(rng.int(61), 2)
        if rng.int(2) == 0 {
            s += "." + (0..<(1 + rng.int(12))).map { _ in String(rng.int(10)) }.joined()
        }
        return s
    }

    static func offset(_ rng: inout RNG) -> String {
        if rng.int(3) == 0 { return "Z" }
        return (rng.int(2) == 0 ? "+" : "-") + pad(rng.int(24), 2) + ":" + pad(rng.int(60), 2)
    }

    /// Structural equality with floats compared bit for bit (any NaN
    /// matches any NaN, since TOML has one `nan`).
    static func same(_ a: TOMLValue, _ b: TOMLValue) -> Bool {
        switch (a, b) {
        case (.float(let x), .float(let y)):
            return x.isNaN ? y.isNaN : x.bitPattern == y.bitPattern
        case (.array(let x), .array(let y)):
            return x.count == y.count && zip(x, y).allSatisfy { same($0, $1) }
        case (.table(let x), .table(let y)):
            return x.count == y.count && x.allSatisfy { key, v in y[key].map { same(v, $0) } ?? false }
        default:
            return a == b
        }
    }
}
