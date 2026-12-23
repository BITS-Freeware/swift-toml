# Status

- **Current milestone:** M8 (Documentation and 0.1.0) — done.
- **Last done:** audit fixes (see log). Before that M8 complete — README API guide (parse/encode/Codable examples, verified against the real API), `CHANGELOG.md` (0.1.0), ADR 0004 (re-export Foundation so `import TOML` alone exposes `Data`). Tagged and pushed `v0.1.0`; CI green (run 46642923683). 83 tests pass, check.sh green.
- **Next step:** none — all milestones done.
- **Blocked on:** nothing.

## Needs the Maintainer

- Decide whether to stop re-exporting Foundation (`@_exported import Foundation`, ADR 0004). Removing it is source-breaking for clients that rely on `import TOML` alone.
- Add the upstream toml-test LICENSE text next to the vendored data (a NOTICE naming the project and MIT license is there for now).
- Decide whether `Lexer`, `Token` and `TokenKind` should stay public (generic names), and whether to adopt Swift 6 language mode.
- Decide whether the encoder should emit `[[table]]` headers for arrays of tables instead of inline tables (ADR 0001).
- Make `TOMLEncoder`/`TOMLDecoder` `Sendable`: they hold custom-strategy closures, so this needs `@Sendable` closure types (source-breaking).

## Log

- 2026-12-23: second review, against Python's tomllib on 90,000 generated documents: stricter bare keys, carriage returns, `infinity`, and table redefinition; encoder rebuilt on a node tree (empty and nested containers, linear time); `URL` as a string; leap seconds and skipped midnights decode.
- 2026-12-04: verification pass: arrays of tables count towards depth, signed floats with `e+` parse, encoder validates date/time text, Codable integer-width crash and UInt64 trap fixed, underflowing floats round, tagged JSON keeps `-0` and U+FEFF; property and mutation fuzz tests; 118 tests pass.
- 2026-12-04: audit fixes: nesting-depth limit (ADR 0005), full fractional-second precision, `-0.0`, float range and offset checks, ASCII-only digit scanning, tool executables no longer products, toml-test NOTICE, 5.10 CI job; 100 tests pass.
- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-11-30: M0 skeleton: TOML package + toml-test-decoder/encoder harnesses, scripts/check.sh, CI (ubuntu + macos), vendored toml-test 1.0.0 cases (717 toml, 208 json) with manifest and SOURCE.md.
- 2026-12-01: M0 done — CI green on ubuntu + macos (run 46548082091).
- 2026-12-01: M1 done — Lexer + 47 unit tests (every token kind, dotted-key vs decimal-point, multi-line strings, escapes, error positions).
- 2026-12-01: M2 done — scalar parser (int/float/bool/string/datetime) + tagged-JSON codec + 47-case scalar conformance test; fixed exponent sign (3e+2), lowercase t/z, fractional-second normalization, bool-as-string.
- 2026-12-01: M3 done — table/array parser (dotted keys, standard/inline tables, arrays, arrays of tables, redefinition rules) + 208-case `valid` conformance test (0 failures); fixed key-position dot-splitting (numeric/dotted/quoted keys) without touching value-position floats/dates; 53 unit tests pass, check.sh green.
- 2026-12-01: M4 done — invalid conformance (509/509 rejected with position); added `createdByDottedKey` flag + Rule A (dotted-key table can't be named by a header) + Rule B (dotted key can't descend into a header-defined table); inline-table newlines allowed only inside values (multi-line strings/arrays), trailing comma rejected; `[[`/`]]` must be adjacent. All 208 valid + 509 invalid pass; 54 unit tests pass.
- 2026-12-01: M5 done — serializer emits inline tables (ADR 0001); round-trip + encoder-harness conformance tests (208 valid each) + 9 encoder unit tests; fixed bare-key ASCII-only and inline-table key quoting. 63 tests pass, check.sh green.
- 2026-12-01: M6 done — `TOMLDecoder`/`TOMLEncoder` (ADR 0002): key + date strategies, nested types, optionals, arrays of tables, clear type-mismatch errors. Date strategy returns a `TOMLValue` (`.iso8601` → bare date token, `.formatted`/`.custom` → quoted string); whole-second dates emit compact `...T07:32:00Z`. 18 Codable unit tests; 81 tests pass, check.sh green.
- 2026-12-01: M7 done — `toml-bench` (deterministic ~1 MiB doc, seeded SplitMix64) with `--quick` <100 ms gate + full median modes, run in release (debug ~4× slower); seeded random-document round-trip test (25 seeds + large tree). `check.sh` builds the benchmark in release and runs `--quick`. 65 ms median (Apple M6, release); 83 tests pass, check.sh green.
- 2026-12-01: ADR 0003 — scoped the <100 ms gate to a **local** Apple Silicon machine. `macos-latest` is an M1 but a shared runner (218 ms vs 335 ms across runs of the identical parser) and `ubuntu-latest` is x86, so CI reports but doesn't gate. Recorded CI numbers in docs/PERF.md.
- 2026-12-01: M8 done — README API guide (parse/encode/Codable examples verified against the real API), CHANGELOG.md (0.1.0), ADR 0004 (re-export Foundation so `import TOML` alone exposes `Data`). Tagged and pushed `v0.1.0`; CI green (run 46642923683). All milestones complete.
- 2026-12-01: moved to BITS-Freeware.
