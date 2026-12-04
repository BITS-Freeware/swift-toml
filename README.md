# swift-toml

A TOML 1.0 parser and serializer for Swift, with no dependencies, that passes
the official [`toml-test`](https://github.com/toml-lang/toml-test) conformance
suite. Works on macOS, iOS and Linux.

Status: v0.1.0. See `ROADMAP.md` and `STATUS.md`. License: MIT.

## Requirements

- Swift 5.10 or later
- macOS 13 / iOS 16 / Linux (Foundation only; no third-party dependencies)

## Installation

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/BITS-Freeware/swift-toml.git", from: "0.1.0")
],
targets: [
    .target(name: "MyTarget", dependencies: [.product(name: "TOML", package: "swift-toml")])
]
```

```swift
import TOML
```

## Parsing

`TOML.parse` returns a `TOMLValue` tree:

```swift
let toml = """
    title = "TOML"

    [owner]
    name = "alice"

    [database]
    enabled = true
    ports = [8080, 8081]
    """

let doc = try TOML.parse(Data(toml.utf8))
// doc == .table([
//     "title": .string("TOML"),
//     "owner": .table(["name": .string("alice")]),
//     "database": .table([
//         "enabled": .bool(true),
//         "ports": .array([.integer(8080), .integer(8081)]),
//     ]),
// ])
```

`TOMLValue` is a public enum:

```swift
public enum TOMLValue: Equatable, Sendable {
    case string(String)
    case integer(Int64)
    case float(Double)
    case bool(Bool)
    case dateTime(String)        // 2024-01-01T00:00:00Z
    case localDateTime(String)   // 2024-01-01T00:00:00
    case localDate(String)       // 2024-01-01
    case localTime(String)       // 00:00:00
    case array([TOMLValue])
    case table([String: TOMLValue])
}
```

Errors are `TOMLError` values carrying a message and, when known, a line and
column:

```swift
do {
    _ = try TOML.parse(Data("bad = ".utf8))
} catch let error as TOMLError {
    print(error.message, "at line", error.line ?? -1)
}
```

## Serializing

`TOML.encode` takes a `TOMLValue` and returns the canonical TOML bytes:

```swift
let value: TOMLValue = .table([
    "title": .string("TOML"),
    "owner": .table(["name": .string("alice")]),
])
let bytes = try TOML.encode(value)
print(String(decoding: bytes, as: UTF8.self))
```

## Codable

For `Codable` models, use `TOMLDecoder` and `TOMLEncoder`. They mirror the
standard `JSONDecoder`/`JSONEncoder` shape, with TOML-specific date and key
strategies (see `docs/decisions/0002-codable-dates-and-keys.md`).

```swift
struct Config: Codable {
    var title: String
    var owner: Owner
    var database: Database

    struct Owner: Codable { var name: String }
    struct Database: Codable {
        var enabled: Bool
        var ports: [Int]
    }
}

let config = try TOMLDecoder().decode(Config.self, from: Data(toml.utf8))
let encoded = try TOMLEncoder().encode(config)
```

### Date strategies

TOML has no single date type; a `Date` field can map to any of the four TOML
date/time forms. The default is `.iso8601`, which encodes a `Date` as an
offset date-time (`2024-01-01T00:00:00Z`) and decodes offset and local
date-time values.

```swift
var encoder = TOMLEncoder()
encoder.dateEncodingStrategy = .formatted("yyyy-MM-dd")   // -> quoted string
encoder.dateEncodingStrategy = .custom { date in ... }     // -> quoted string

var decoder = TOMLDecoder()
decoder.dateDecodingStrategy = .custom { string in ... }
```

TOML has no null: encoding a `nil` optional omits the key entirely.

### Key strategies

```swift
var encoder = TOMLEncoder()
encoder.keyEncodingStrategy = .convertAllKeysToUppercase

var decoder = TOMLDecoder()
decoder.keyDecodingStrategy = .convertAllKeysToLowercase
```

## Round-tripping

`parse` then `encode` is stable: a document that parses also re-serializes to
a document that parses to the same `TOMLValue` tree. This is exercised by the
conformance round-trip tests and a seeded random-document fuzz test.

## Limits and precision

- Nesting depth: arrays, inline tables and dotted-key parts nested deeper
  than 256 levels make `TOML.parse` throw a `TOMLError` whose `kind` is
  `.limitExceeded`. Pass `maxDepth:` to `TOML.parse` or `TOML.encode` to change
  the limit.
- Date-times and times keep every fractional-second digit written in the
  source.
- A float literal that overflows to infinity (`1e400`) or underflows to zero
  (`1e-400`) is rejected; write `inf` explicitly if you mean infinity.

## Performance

A 1 MB document parses in under 100 ms on an M-series Mac (65 ms median on an
Apple M6, release build). See `docs/PERF.md`.

## Conformance

The parser and serializer pass the official `toml-test` suite (valid, invalid
and round-trip cases), vendored under `Tests/TOMLTests/Conformance/toml-test/`.
