# Changelog

All notable changes to swift-toml are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); the project adheres
to [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-01

First release. A dependency-free TOML 1.0 parser and serializer for Swift,
with `Codable` support, that passes the official `toml-test` conformance
suite (208 valid, 509 invalid, and round-trip cases).

### Added

- **Parser** — a single-pass recursive-descent parser for every TOML 1.0
  construct: basic, literal and multi-line strings (all escapes, Unicode
  validation); integers (decimal, hex, octal, binary, underscores, overflow);
  floats (including `inf` and `nan`); booleans; offset and local date-times,
  local dates and times; key/value pairs, dotted keys, standard tables, inline
  tables, arrays, arrays of tables, and every redefinition rule.
- **Serializer** — `TOMLValue` to canonical TOML text, round-tripping every
  valid conformance case and passing the encoder harness.
- **`Codable` support** — `TOMLDecoder` and `TOMLEncoder` mirroring the
  standard `JSONDecoder`/`JSONEncoder` shape, with TOML-specific date and key
  strategies, nested types, optionals and arrays of tables.
- **Public API** — `TOML.parse` / `TOML.encode` over a `TOMLValue` tree, plus
  `TOML.taggedJSON` / `TOML.value(fromTaggedJSON:)` for the toml-test harness
  protocol. `TOMLError` carries a message and, when known, a line and column.
  The `TOML` module re-exports Foundation, so `import TOML` alone is enough to
  call the API.
- **Performance** — a 1 MB document parses in under 100 ms on an M-series Mac
  (65 ms median on an Apple M6, release build). See `docs/PERF.md`.
- **Fuzzing** — a seeded random-document round-trip test.
- **Documentation** — a README API guide with examples and this changelog.

### Notes

- `import TOML` is sufficient: the module re-exports Foundation because the
  public API is `Data`-based.
- TOML has no null: encoding a `nil` optional omits the key entirely.
- The <100 ms benchmark target is enforced only on a local Apple Silicon
  machine; CI reports the timing without gating (ADR 0003).
