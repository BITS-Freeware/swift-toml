# Status

- **Current milestone:** M2 (Values)
- **Last done:** M1 complete — Lexer tokenizes every TOML 1.0 construct (punctuation, bare keys, numbers, booleans, dates/times, basic/literal/multi-line strings, escapes) with line/column; 47 unit tests pass, covering every token kind and the main error cases.
- **Next step:** M2: parse scalar values (strings, integers, floats, booleans, dates/times) into TOMLValue.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-11-30: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-11-30: M0 skeleton: TOML package + toml-test-decoder/encoder harnesses, scripts/check.sh, CI (ubuntu + macos), vendored toml-test 1.0.0 cases (717 toml, 208 json) with manifest and SOURCE.md.
- 2026-12-01: M0 done — CI green on ubuntu + macos (run 46548082091).
- 2026-12-01: M1 done — Lexer + 47 unit tests (every token kind, dotted-key vs decimal-point, multi-line strings, escapes, error positions).
