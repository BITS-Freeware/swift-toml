# Changelog

All notable changes to swift-toml are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); the project adheres
to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-12-23

### Security

- `TOML.parse` no longer crashes on deeply nested input (arrays, inline
  tables, long dotted keys or headers). Nesting deeper than `maxDepth`
  (default 256) throws a `TOMLError` with `kind == .limitExceeded`.
  `TOML.encode` and the tagged-JSON codec apply the same limit.
- A long bare key with many hyphens no longer takes quadratic time to parse
  (a 100 KB key took 30 seconds).

### Changed

- Behavior change: `TOMLEncoder` writes a `URL` as a string, not as a
  `{ relative = "..." }` table. `TOMLDecoder` reads both forms.
- Behavior change: a key whose value encodes as nil is omitted; it threw.
- Behavior change: date-times and times keep all fractional-second digits as
  written; they were previously padded or truncated to three digits.
- Behavior change: float literals that overflow (`1e400`) are rejected
  instead of becoming infinity. Literals too small to represent (`1e-400`)
  still round to the nearest double (a subnormal or a signed zero), as
  IEEE 754 binary64 conversion does.
- Behavior change: an offset hour of 24 (`+24:00`) is rejected.
- The encoder writes an empty table as `{}` instead of `{  }`.
- `toml-bench`, `toml-test-decoder` and `toml-test-encoder` are no longer
  package products (the targets remain), so they are not built for clients.

### Added

- `TOML.defaultMaxDepth`, `TOML.parse(_:maxDepth:)` and
  `TOML.encode(_:maxDepth:)` (the one-argument forms remain, with the
  default limit), and `TOMLError.kind` (`.syntax`, `.limitExceeded`).
- Hostile-input regression tests; a `NOTICE` for the vendored toml-test
  data; a Swift 5.10 CI job.

### Fixed

- `TOMLEncoder` encodes empty arrays, empty dictionaries, and types without
  properties. Any value that held one threw "no value encoded".
- `TOMLEncoder` writes a nested keyed container as a table under its key. Its
  keys were merged into the parent table, overwriting keys of the same name.
- `TOMLEncoder` applies the key strategy to nested unkeyed containers, and
  gives a super encoder of an array its own element, which
  `TOMLDecoder` reads back.
- `TOMLEncoder` takes linear time for large arrays and dictionaries (80,000
  integers took 18 seconds).
- The parser rejects `infinity` as a float (TOML has only `inf`), a carriage
  return without a newline in a multi-line string, `:` and `+` in a bare
  key, a newline inside an empty inline table, and a header for a table that
  a dotted key already defined.
- An invalid value error carries its line and column.
- `TOMLDecoder` decodes a local date whose midnight a daylight-saving change
  skips, and leap seconds (`23:59:60`). Both threw.
- `TOMLEncoder` no longer crashes with a stack overflow when a value holds
  an `Int8`, `Int16`, `Int32`, `UInt8`, `UInt16` or `UInt32`, and throws
  instead of trapping for a `UInt64` or `UInt` above `Int64.max`.
- `TOMLDecoder` throws instead of returning infinity when a finite float is
  too large for `Float`.
- `TOMLDecoder` hands dates to the formatters with exactly three
  fractional digits (truncated), now that values keep every digit.
- A signed float with a signed exponent (`-1e+5`, `+1.5E+5`) parsed as an
  error. The encoder writes large negative floats this way, so values such
  as `-1.5e300` did not survive an encode and parse.
- The encoder keeps the sign of `-0.0`.
- The tagged-JSON codec writes `-0.0` as `"-0"` (as toml-test expects),
  keeps a U+FEFF at the start of a string or key (some Foundation versions
  dropped it), and rejects a malformed float instead of reading it as NaN.
- Behavior change: the encoder refuses date and time values whose text is
  not a valid TOML value of that kind (it wrote the text verbatim, so a
  value built in code could corrupt the document), and writes valid ones in
  canonical form (`T` and `Z` upper case).
- Number scanning only accepts ASCII digits and checks digits per radix.
- README links to the correct toml-test repository.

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
