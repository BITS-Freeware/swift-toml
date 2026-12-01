# ADR 0002: Codable date and key strategies

## Context

M6 adds `TOMLDecoder` and `TOMLEncoder`. TOML has four date forms (offset
date-time, local date-time, local date, local time) and `Date` has no
canonical TOML representation, so the mapping needs a policy. Key strategies
also need a policy: TOML keys are case-sensitive and quoted keys may be any
string, so there is no single "default" key shape.

## Decision

- Dates are carried as their canonical TOML string form in `TOMLValue`
  (already the case). `TOMLDecoder`/`TOMLEncoder` expose a date strategy:
  `.iso8601` (default), `.formatted(String)`, `.custom`.
- Decoding a `Date` accepts any of the four TOML date forms. Offset
  date-times use their offset; local forms are interpreted in the current
  time zone (local date at midnight, local time at today's date).
- Encoding a `Date` emits an offset date-time in UTC (the only TOML form
  that round-trips a `Date` unambiguously). Fractional seconds are included
  only when the date has a sub-second component, so whole-second dates use
  the compact form `1979-05-27T07:32:00Z`.
- Key strategies mirror `JSONSerialization` naming: the decoder offers
  `.useDefaultKeys` (default) and `.convertAllKeysToLowercase`; the encoder
  offers `.useDefaultKeys` (default) and `.convertAllKeysToUppercase`.
- Type mismatches throw `TOMLError` with a message naming the expected type,
  the found type and the key path (e.g. `expected string, found integer at
  "server.port"`).

## Consequences

- `Date` round-trips at sub-second precision only when the source document
  has fractional seconds; a `Date` encoded by `TOMLEncoder` carries
  fractional seconds in UTC only when it has a sub-second component.
- Local date-times decoded to `Date` depend on the machine time zone; tests
  must pin the time zone or use offset date-times.
