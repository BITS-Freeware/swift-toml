import Foundation
import XCTest
@testable import TOML

/// Seeded mutation fuzzing over the vendored toml-test documents.
///
/// Each case takes a corpus file and applies a few random mutations (bit
/// flips, truncation, duplicated or spliced slices, deep nesting, huge
/// numbers, invalid UTF-8, non-ASCII digits, combining marks, U+FEFF,
/// control characters). Parsing must return or throw a `TOMLError`; a trap
/// would kill the test process. Whatever parses must also encode, parse
/// back to the same value, and round-trip through tagged JSON.
///
/// The suite runs a few hundred cases. For a longer run set
/// `TOML_FUZZ_CASES` (and optionally `TOML_FUZZ_SEED`) and use a release
/// build; a crash names no case, so narrow it down by seed.
final class MutationFuzzTests: XCTestCase {
    typealias RNG = RoundTripFuzzTests.SplitMix64

    func testMutatedCorpusNeverTraps() throws {
        let env = ProcessInfo.processInfo.environment
        let cases = env["TOML_FUZZ_CASES"].flatMap { Int($0) } ?? 400
        let firstSeed = env["TOML_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0xF022
        let corpus = try loadCorpus()
        XCTAssertGreaterThan(corpus.count, 700)
        var accepted = 0
        for n in 0..<cases {
            let seed = firstSeed &+ UInt64(n)
            var rng = RNG(seed: seed)
            var bytes = rng.pick(corpus)
            for _ in 0..<(1 + rng.int(3)) { mutate(&bytes, rng: &rng, corpus: corpus) }
            let value: TOMLValue
            do {
                value = try TOML.parse(Data(bytes))
            } catch is TOMLError {
                continue
            } catch {
                XCTFail("seed \(seed): threw a non-TOMLError: \(error)")
                continue
            }
            accepted += 1
            do {
                let again = try TOML.parse(TOML.encode(value))
                XCTAssertTrue(PropertyValues.same(again, value), "seed \(seed): encode/parse changed the value")
                let json = try TOML.value(fromTaggedJSON: Data(TOML.taggedJSON(value).utf8))
                XCTAssertTrue(PropertyValues.same(json, value), "seed \(seed): tagged JSON changed the value")
            } catch {
                XCTFail("seed \(seed): accepted document does not round-trip: \(error)")
            }
        }
        // Sanity: the mutations are not so destructive that nothing parses.
        XCTAssertGreaterThan(accepted, cases / 20)
    }

    private func loadCorpus() throws -> [[UInt8]] {
        let bundle = Bundle.module
        let root = try XCTUnwrap(
            bundle.url(forResource: "toml-test", withExtension: nil, subdirectory: "Conformance")
                ?? bundle.url(forResource: "toml-test", withExtension: nil)
        )
        return try ConformanceTableTests.tomlFiles(under: root).map { [UInt8](try Data(contentsOf: $0)) }
    }

    private static let fragments: [[UInt8]] = [
        "١٢٣", "٠", "1.٥", "\u{301}", "\u{FEFF}", "\u{2028}", "\u{85}", "\u{0}", "\r", "\r\n", "\u{7F}",
        "\"", "'''", "\"\"\"", "\\", "\\u", "\\UFFFFFFFF", "\\uD800", "=", ".", "[", "]", "[[", "{", "}", ",",
        "#", "e", "e+", "_", "0x", "-", "+", "inf", "nan", ":", "T", "Z", " ", "\t", "\n",
        "1979-05-27T07:32:00.999999999+23:59", "24:00:00", "-0.0", "1e400", "1e-400",
        "9223372036854775808", "-9223372036854775809",
    ].map { Array($0.utf8) }

    private func mutate(_ b: inout [UInt8], rng: inout RNG, corpus: [[UInt8]]) {
        let at = b.isEmpty ? 0 : rng.int(b.count + 1)
        switch rng.int(11) {
        case 0 where !b.isEmpty:
            let i = rng.int(b.count)
            b[i] ^= UInt8(1 << rng.int(8))
        case 1 where !b.isEmpty:
            b[rng.int(b.count)] = UInt8(truncatingIfNeeded: rng.next())
        case 2:
            b.removeSubrange(at..<b.count)
        case 3 where !b.isEmpty:
            let start = rng.int(b.count)
            let end = min(b.count, start + 1 + rng.int(64))
            b.insert(contentsOf: Array(b[start..<end]), at: at)
        case 4:
            let other = rng.pick(corpus)
            guard !other.isEmpty else { return }
            let start = rng.int(other.count)
            b.insert(contentsOf: other[start..<min(other.count, start + 1 + rng.int(80))], at: at)
        case 5:
            let depth = rng.pick([10, 255, 256, 257, 2_000, 20_000])
            let (open, close) = rng.pick([("[", "]"), ("{a=", "}"), ("{ a.b = ", " }"), ("a.", "")])
            let middle = rng.int(2) == 0 ? "1" : ""
            let text = String(repeating: open, count: depth) + middle
                + String(repeating: close, count: rng.int(3) == 0 ? depth / 2 : depth)
            b.insert(contentsOf: Array(text.utf8), at: at)
        case 6:
            let digits = String(repeating: rng.pick(["9", "0", "1_"]), count: rng.pick([20, 400, 5_000]))
            let number = rng.pick(["", "-", "0x", "1.", "1e", "1e-", "0."]) + digits + rng.pick(["", "1", "e5"])
            b.insert(contentsOf: Array(("a = " + number + "\n").utf8), at: rng.int(2) == 0 ? 0 : at)
        case 7:
            // Invalid UTF-8: lone surrogate, overlong form, stray continuation.
            b.insert(contentsOf: rng.pick([[0xED, 0xA0, 0x80], [0xC0, 0xAF], [0x80], [0xF4, 0x90, 0x80, 0x80], [0xFF]]), at: at)
        case 8 where !b.isEmpty:
            let start = rng.int(b.count)
            b.removeSubrange(start..<min(b.count, start + 1 + rng.int(16)))
        default:
            b.insert(contentsOf: rng.pick(Self.fragments), at: at)
        }
    }
}
