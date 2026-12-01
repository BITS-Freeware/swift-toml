# Status

- **Current milestone:** M3 (Tables and arrays)
- **Last done:** M2 complete — every `valid` toml-test scalar case (47 files: integer, float, bool, string, datetime) decodes correctly; tagged-JSON codec added; 52 unit tests pass.
- **Next step:** M3: parse key/value pairs, dotted keys, standard/inline tables, arrays, arrays of tables, and redefinition rules; run every `valid` case through the decoder harness.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-11-30: M0 skeleton: TOML package + toml-test-decoder/encoder harnesses, scripts/check.sh, CI (ubuntu + macos), vendored toml-test 1.0.0 cases (717 toml, 208 json) with manifest and SOURCE.md.
- 2026-12-01: M0 done — CI green on ubuntu + macos (run 46548082091).
- 2026-12-01: M1 done — Lexer + 47 unit tests (every token kind, dotted-key vs decimal-point, multi-line strings, escapes, error positions).
- 2026-12-01: M2 done — scalar parser (int/float/bool/string/datetime) + tagged-JSON codec + 47-case scalar conformance test; fixed exponent sign (3e+2), lowercase t/z, fractional-second normalization, bool-as-string.
