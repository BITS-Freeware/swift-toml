# Status

- **Current milestone:** M5 (Serializer)
- **Last done:** M4 complete — every `invalid` toml-test case (509 files) is rejected with a clear error and position; added invalid-conformance test. All 208 `valid` + 509 `invalid` cases pass; 54 unit tests pass.
- **Next step:** M5: serializer — round-trip and encoder tests pass.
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
