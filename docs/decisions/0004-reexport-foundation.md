# ADR 0004: Re-export Foundation from the TOML module

## Context

The public API is `Data`-based: `TOML.parse(_ data: Data)`,
`TOML.encode(_ value: TOMLValue) -> Data`, and the `Codable` entry points all
take or return `Data`. `Data` lives in Foundation. Without a re-export, a
consumer who writes `import TOML` and calls `TOML.parse(Data(...))` gets
"cannot find 'Data' in scope" and must also write `import Foundation`.

## Decision

The `TOML` module re-exports Foundation (`@_exported import Foundation` in
`TOML.swift`), so `import TOML` alone is sufficient to call the API.

## Consequences

- `import TOML` is enough for the common case; no second import needed. This
  matches the convention of data-format libraries whose API is built on
  Foundation types.
- Consumers transitively see Foundation symbols through the `TOML` import.
  This is the expected, harmless side effect of the re-export and is the
  standard behavior of `@_exported import`.
- No new dependency is added; Foundation is already a required import of every
  source file in the module.
