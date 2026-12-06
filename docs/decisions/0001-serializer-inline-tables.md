# 0001 — Serializer emits inline tables, not header sections

## Context

M5 requires a `TOMLValue` → TOML serializer that round-trips every valid
toml-test case (parse, serialize, parse gives the same value) and passes the
encoder harness. A serializer could emit nested tables either as `[header]`
sections or as inline tables (`{ ... }`).

Header sections impose ordering constraints: a parent table must appear before
its sub-tables, and a table created by a dotted key cannot later be named by a
header (Rule A from M4). Reconstructing a valid header ordering from an
unordered `[String: TOMLValue]` tree is fiddly and easy to get wrong.

## Decision

The serializer emits **all** tables as inline tables. A top-level table is
emitted as a sequence of `key = value` lines where every value that is itself a
table is rendered inline (`{ ... }`), recursively. This is always
semantically equivalent to the parsed value and round-trips exactly, with no
ordering constraints.

Consequences:

- Output is a single flat top-level section (no `[header]` lines). This is
  valid TOML and parses back to an identical value.
- Keys are emitted bare only when they are ASCII `[A-Za-z0-9_-]`; everything
  else (including non-ASCII letters and empty keys) is a quoted basic string.
- Strings are emitted as basic (double-quoted) strings with full escaping
  (control chars as `\uXXXX`), so they always re-parse to the same value.
- Dates are stored in canonical form by the parser and emitted verbatim.
- Integer-valued floats keep a `.0` (or exponent) so they re-parse as floats,
  not integers.
- Key order is deterministic (sorted) so output is stable across runs.

## Consequences

- Round-tripping is trivially correct: the parser accepts inline tables and
  dotted/quoted keys, and the serializer never emits a construct the parser
  rejects.
- Output is not human-idiomatic TOML (no section headers). That is acceptable
  for a correctness-first library; a pretty-printer with section headers can be
  added later as an option without changing the value model.
