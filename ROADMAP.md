# Roadmap

Goal: `swift-toml` 0.1.0, a dependency-free TOML 1.0 library for Swift (5.10+, macOS 13+, iOS 16+, Linux) that passes every valid and invalid case of [toml-test](https://github.com/toml-lang/toml-test) for TOML 1.0.0, with a `Codable` decoder and encoder.

Fixed choices: Swift Package Manager only; no dependencies outside the Swift standard library and Foundation; MIT license; `scripts/check.sh` runs exactly what CI runs.

## M0: Skeleton and CI
Package `TOML` (library) and `toml-test-decoder` / `toml-test-encoder` executables (the toml-test harness protocol), `scripts/check.sh` (swift build, swift test), `.github/workflows/ci.yml` on `ubuntu-latest` and `macos-latest` (the repository is public, so hosted runners are free). Vendor toml-test's TOML 1.0.0 cases under `Tests/Conformance/toml-test/` with a `SOURCE.md` naming the upstream commit.
Done when: `scripts/check.sh` passes locally and on CI.

## M1: Lexer
Tokens for every TOML 1.0 construct, with line and column on every token and error.
Done when: unit tests cover every token kind and the main error cases.

## M2: Values
Strings (basic, literal, multi-line, all escapes, Unicode validation), integers (decimal, hex, octal, binary, underscores, overflow), floats (incl. inf and nan), booleans, offset and local date-times, local dates and times.
Done when: every `valid` toml-test case for scalar values decodes correctly.

## M3: Tables and arrays
Key/value pairs, dotted keys, standard tables, inline tables, arrays, arrays of tables, and every redefinition rule.
Done when: every `valid` toml-test case passes through the decoder harness.

## M4: Invalid documents
Every `invalid` case is rejected, with a clear error and position.
Done when: all valid and invalid TOML 1.0.0 cases pass. Record the pass count in `STATUS.md`.

## M5: Serializer
`TOMLValue` to text, round-tripping every valid case (parse, serialize, parse gives the same value) and the encoder harness passing toml-test's encoder cases.
Done when: round-trip and encoder tests pass.

## M6: Codable
`TOMLDecoder` and `TOMLEncoder` with key and date strategies, nested types, optionals and arrays of tables.
Done when: tests cover each `Codable` feature, including clear errors for type mismatches.

## M7: Performance and fuzzing
A benchmark (a 1 MB document parses in under 100 ms on an M-series Mac, recorded in `docs/PERF.md`) and a seeded random-document round-trip test.
Done when: both run in `scripts/check.sh` (the benchmark in a quick mode) and pass.

## M8: Documentation and 0.1.0
DocC or README API guide with examples, `CHANGELOG.md`, and tag `v0.1.0`.
Done when: the tag is pushed with CI green. Then list "Move to BITS-Freeware" under Needs the Maintainer.
