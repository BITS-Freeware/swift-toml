import Foundation
import XCTest
@testable import TOML

/// M7: seeded random-document round-trip test.
///
/// Builds a deterministic random `TOMLValue` tree (seeded PRNG), encodes it
/// to TOML text, parses it back, and asserts the two values are equal. This
/// exercises the serializer and parser against a wide variety of random
/// structures (nested tables, arrays, and every scalar kind) without having
/// to hand-write valid TOML.
final class RoundTripFuzzTests: XCTestCase {
    /// SplitMix64: small, fast, deterministic. Same seed → same sequence.
    struct SplitMix64 {
        private var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func int(_ range: Int) -> Int { Int(next() % UInt64(range)) }
        mutating func pick<T>(_ arr: [T]) -> T { arr[int(arr.count)] }
    }

    // Bare-key alphabet: always a valid unquoted TOML key.
    private let keyChars = Array("abcdefghijklmnopqrstuvwxyz0123456789_-")

    private func randomKey(_ rng: inout SplitMix64) -> String {
        let len = 3 + rng.int(6)
        return String((0..<len).map { _ in rng.pick(keyChars) })
    }

    private func randomScalar(_ rng: inout SplitMix64) -> TOMLValue {
        switch rng.int(6) {
        case 0: return .string("str-\(rng.int(1000))")
        case 1: return .integer(Int64(rng.int(1_000_000)))
        case 2: return .float(Double(rng.int(100_000)) / 100.0)
        case 3: return .bool(rng.next() % 2 == 0)
        case 4: return .dateTime("2024-01-15T10:30:00Z")
        default: return .localDate("2024-01-15")
        }
    }

    private func randomValue(_ rng: inout SplitMix64, depth: Int) -> TOMLValue {
        if depth > 3 { return randomScalar(&rng) }
        switch rng.int(4) {
        case 0:
            let n = rng.int(5)
            return .array((0..<n).map { _ in randomValue(&rng, depth: depth + 1) })
        case 1:
            var table: [String: TOMLValue] = [:]
            let n = rng.int(5)
            for _ in 0..<n {
                table[randomKey(&rng)] = randomValue(&rng, depth: depth + 1)
            }
            return .table(table)
        default:
            return randomScalar(&rng)
        }
    }

    /// The root must be a table (TOML.encode requires a top-level table).
    private func randomRoot(_ rng: inout SplitMix64) -> TOMLValue {
        var table: [String: TOMLValue] = [:]
        let n = 3 + rng.int(6)
        for _ in 0..<n {
            table[randomKey(&rng)] = randomValue(&rng, depth: 1)
        }
        return .table(table)
    }

    func testSeededRoundTrip() throws {
        for seed in 0..<25 {
            var rng = SplitMix64(seed: UInt64(seed))
            let original = randomRoot(&rng)
            let data = try TOML.encode(original)
            let reparsed = try TOML.parse(data)
            XCTAssertEqual(reparsed, original, "round-trip failed for seed \(seed)")
        }
    }

    /// A single larger tree, to exercise deeper nesting and bigger arrays.
    func testLargeSeededRoundTrip() throws {
        var rng = SplitMix64(seed: 0xBEEF)
        var table: [String: TOMLValue] = [:]
        for i in 0..<40 {
            table["k\(i)"] = randomValue(&rng, depth: 1)
        }
        let original = TOMLValue.table(table)
        let data = try TOML.encode(original)
        let reparsed = try TOML.parse(data)
        XCTAssertEqual(reparsed, original)
    }
}
