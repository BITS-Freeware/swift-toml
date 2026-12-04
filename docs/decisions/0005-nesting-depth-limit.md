# 0005 — Nesting depth limit

## Context

The parser is recursive descent. Input such as 10,000 nested arrays, 100,000
nested inline tables or a 50,000-part dotted header overflowed the stack and
killed the host process, which Swift cannot catch. The same shape of attack
applies to the serializer and the tagged-JSON codec when handed a deep
`TOMLValue`.

## Decision

`TOML.parse` and `TOML.encode` take a `maxDepth` argument (default
`TOML.defaultMaxDepth`, 256). Depth is a value's nesting level in the
document tree, with the root at 0: each array, inline table, table-header
part, array of tables (and its element table) and dotted-key part adds one.
The parser, the serializer and the tagged-JSON codec all count this way, so
any document that parses also encodes, and dotted keys inside nested inline
tables cannot multiply the depth. Exceeding it throws a `TOMLError`
with the new `kind` value `.limitExceeded`. `TOMLError.kind` defaults to
`.syntax`, so existing initializer calls keep working.

Fractional seconds are no longer normalised to milliseconds by the library;
that normalisation now lives in the conformance test comparison only.

## Consequences

- Documents nested deeper than 256 levels no longer parse unless the caller
  raises the limit; the default is far above real configuration files.
- Raising `maxDepth` far beyond a few thousand again risks a stack overflow
  on small thread stacks; the caller owns that choice.
- Measured on Linux (Swift 6.2) on a 512 KB thread: release builds handle
  over 1,000 levels of nested inline tables, about four times the default;
  debug builds use roughly 10 KB of stack per inline-table level and
  overflow below 64 levels. Debug-build callers on small stacks need a lower
  limit; an iterative parser would remove this but is a larger change.
- The tagged-JSON codec uses the default limit.
