# Status

- **Current milestone:** M6 (Codable)
- **Last done:** M5 complete — serializer (`TOML.encode`) emits inline tables; round-trips all 208 valid cases (parse→encode→parse) and the encoder harness (tagged-JSON→encode→parse) passes; 9 encoder unit tests + 2 conformance tests added. 63 tests pass, check.sh green.
- **Next step:** M6: Codable — `TOMLDecoder`/`TOMLEncoder` with key and date strategies, nested types, optionals, arrays of tables; tests cover each feature incl. clear type-mismatch errors.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-11-30: M0 skeleton: TOML package + toml-test-decoder/encoder harnesses, scripts/check.sh, CI (ubuntu + macos), vendored toml-test 1.0.0 cases (717 toml, 208 json) with manifest and SOURCE.md.
- 2026-12-01: M0 done — CI green on ubuntu + macos (run 46548082091).
- 2026-12-01: M1 done — Lexer + 47 unit tests (every token kind, dotted-key vs decimal-point, multi-line strings, escapes, error positions).
- 2026-12-01: M2 done — scalar parser (int/float/bool/string/datetime) + tagged-JSON codec + 47-case scalar conformance test; fixed exponent sign (3e+2), lowercase t/z, fractional-second normalization, bool-as-string.
- 2026-12-01: M3 done — table/array parser (dotted keys, standard/inline tables, arrays, arrays of tables, redefinition rules) + 208-case `valid` conformance test (0 failures); fixed key-position dot-splitting (numeric/dotted/quoted keys) without touching value-position floats/dates; 53 unit tests pass, check.sh green.
- 2026-12-01: M4 done — invalid conformance (509/509 rejected with position); added `createdByDottedKey` flag + Rule A (dotted-key table can't be named by a header) + Rule B (dotted key can't descend into a header-defined table); inline-table newlines allowed only inside values (multi-line strings/arrays), trailing comma rejected; `[[`/`]]` must be adjacent. All 208 valid + 509 invalid pass; 54 unit tests pass.
- 2026-12-01: M5 done — serializer emits inline tables (ADR 0001); round-trip + encoder-harness conformance tests (208 valid each) + 9 encoder unit tests; fixed bare-key ASCII-only and inline-table key quoting. 63 tests pass, check.sh green.
