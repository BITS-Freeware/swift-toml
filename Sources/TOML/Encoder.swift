import Foundation

/// Serializes a `TOMLValue` tree to TOML 1.0 text.
///
/// The serializer emits nested tables and arrays of tables as *inline*
/// tables (`{ ... }`) rather than `[header]` sections. This is always
/// semantically equivalent to the parsed value and round-trips exactly,
/// without the ordering constraints that header sections impose.
enum TOMLSerializer {
    /// Serializes a document (a top-level table) to TOML text.
    static func encode(_ value: TOMLValue, maxDepth: Int = TOML.defaultMaxDepth) throws -> Data {
        guard case .table(let root) = value else {
            throw TOMLError(message: "top-level TOML value must be a table")
        }
        var out = ""
        for (key, v) in ordered(root) {
            out += "\(encodeKey(key)) = \(try encodeValue(v, depth: 0, maxDepth: maxDepth))\n"
        }
        return Data(out.utf8)
    }

    // MARK: - Values

    static func encodeValue(_ value: TOMLValue, depth: Int = 0, maxDepth: Int = TOML.defaultMaxDepth) throws -> String {
        switch value {
        case .string(let s):
            return encodeString(s)
        case .integer(let i):
            return String(i)
        case .float(let f):
            return encodeFloat(f)
        case .bool(let b):
            return b ? "true" : "false"
        case .dateTime(let s), .localDateTime(let s), .localDate(let s), .localTime(let s):
            return try encodeDateTime(value, text: s)
        case .array(let arr):
            try checkDepth(depth + 1, maxDepth)
            let items = try arr.map { try encodeValue($0, depth: depth + 1, maxDepth: maxDepth) }
            return "[" + items.joined(separator: ", ") + "]"
        case .table(let table):
            return try encodeInlineTable(table, depth: depth, maxDepth: maxDepth)
        }
    }

    /// Emits a date or time in canonical form. The text of a value built in
    /// code is not checked anywhere else, and written verbatim it could
    /// corrupt the document or add keys, so text that is not a valid TOML
    /// value of the same kind throws.
    private static func encodeDateTime(_ value: TOMLValue, text: String) throws -> String {
        switch (value, try? ValueParser.value(from: text)) {
        case (.dateTime, .dateTime(let s)?), (.localDateTime, .localDateTime(let s)?),
             (.localDate, .localDate(let s)?), (.localTime, .localTime(let s)?):
            return s
        default:
            throw TOMLError(message: "invalid date or time value \(text.debugDescription)")
        }
    }

    // MARK: - Keys

    /// Emits a key, bare when possible and quoted otherwise.
    static func encodeKey(_ key: String) -> String {
        if isBareKey(key) {
            return key
        }
        return encodeString(key)
    }

    /// A bare key is 1+ characters of the ASCII set `[A-Za-z0-9_-]`.
    /// Non-ASCII letters/digits must be quoted (TOML bare keys are ASCII-only).
    private static func isBareKey(_ key: String) -> Bool {
        guard !key.isEmpty else { return false }
        for scalar in key.unicodeScalars {
            let v = scalar.value
            let isASCIIAlnum = (v >= 0x30 && v <= 0x39)   // 0-9
                || (v >= 0x41 && v <= 0x5A)               // A-Z
                || (v >= 0x61 && v <= 0x7A)               // a-z
            if !isASCIIAlnum && v != 0x5F && v != 0x2D {  // _ -
                return false
            }
        }
        return true
    }

    // MARK: - Strings

    /// Emits a basic (double-quoted) string with all required escapes.
    static func encodeString(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    // Control characters: \uXXXX.
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
        return out
    }

    // MARK: - Floats

    /// Emits a float in a form the parser accepts and that round-trips.
    static func encodeFloat(_ f: Double) -> String {
        if f.isNaN { return "nan" }
        if f == .infinity { return "inf" }
        if f == -.infinity { return "-inf" }
        // Integer-valued floats must keep a fractional part or exponent to
        // parse as a float, not an integer.
        if f == 0 { return f.sign == .minus ? "-0.0" : "0.0" }
        if f == f.rounded() && abs(f) < 1e15 {
            return "\(Int64(f)).0"
        }
        // The shortest round-trip representation.
        var text = String(f)
        // Guarantee it parses as a float: add ".0" if it looks integral.
        if !text.contains(".") && !text.contains("e") && !text.contains("E") {
            text += ".0"
        }
        return text
    }

    // MARK: - Inline tables

    static func encodeInlineTable(
        _ table: [String: TOMLValue], depth: Int = 0, maxDepth: Int = TOML.defaultMaxDepth
    ) throws -> String {
        try checkDepth(depth + 1, maxDepth)
        if table.isEmpty { return "{}" }
        let pairs = try ordered(table).map {
            "\(encodeKey($0)) = \(try encodeValue($1, depth: depth + 1, maxDepth: maxDepth))"
        }
        return "{ " + pairs.joined(separator: ", ") + " }"
    }

    private static func checkDepth(_ depth: Int, _ maxDepth: Int) throws {
        if depth > maxDepth {
            throw TOMLError(
                message: "nesting depth exceeds the limit of \(maxDepth)",
                kind: .limitExceeded
            )
        }
    }

    /// Deterministic key order (sorted by key).
    private static func ordered(_ table: [String: TOMLValue]) -> [(String, TOMLValue)] {
        table.sorted { $0.key < $1.key }
    }
}
