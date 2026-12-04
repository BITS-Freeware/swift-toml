import Foundation

/// Encodes and decodes the tagged JSON format used by the toml-test harness.
///
/// Each scalar is `{"type": <name>, "value": <value>}`. A table is a JSON
/// object mapping keys to tagged values; an array is a JSON array of tagged
/// values.
enum TaggedJSON {
    // MARK: - Encoding

    /// Encodes a value as tagged JSON text.
    static func encode(_ value: TOMLValue) throws -> String {
        let json = try jsonValue(for: value)
        let data = try JSONSerialization.data(
            withJSONObject: json,
            options: [.sortedKeys, .withoutEscapingSlashes]
        )
        guard let text = String(data: escapingByteOrderMarks(data, from: 0), encoding: .utf8) else {
            throw TOMLError(message: "failed to encode tagged JSON")
        }
        return text
    }

    /// Builds a JSON-compatible object for a value. `depth` is the value's
    /// nesting level, with the document root at 0, as the serializer counts.
    private static func jsonValue(for value: TOMLValue, depth: Int = 0) throws -> Any {
        switch value {
        case .table(let table):
            try checkDepth(depth)
            var dict: [String: Any] = [:]
            for (key, v) in table {
                dict[key] = try jsonValue(for: v, depth: depth + 1)
            }
            return dict
        case .array(let array):
            try checkDepth(depth)
            return try array.map { try jsonValue(for: $0, depth: depth + 1) }
        case .string(let s):
            return tag("string", value: s)
        case .integer(let i):
            return tag("integer", value: String(i))
        case .float(let f):
            return tag("float", value: floatString(f))
        case .bool(let b):
            // Bool value is a JSON boolean, not a string.
            return ["type": "bool", "value": b]
        case .dateTime(let s):
            return tag("datetime", value: s)
        case .localDateTime(let s):
            return tag("datetime-local", value: s)
        case .localDate(let s):
            return tag("date-local", value: s)
        case .localTime(let s):
            return tag("time-local", value: s)
        }
    }

    private static func tag(_ type: String, value: String) -> [String: Any] {
        ["type": type, "value": value]
    }

    /// A float string in the harness's canonical form: the shortest
    /// round-trip representation, with integer-valued floats written without
    /// a fractional part (e.g. 300.0 → "300", 3.14 → "3.14").
    private static func floatString(_ f: Double) -> String {
        if f.isNaN { return "nan" }
        if f == .infinity { return "inf" }
        if f == -.infinity { return "-inf" }
        if f == 0 { return f.sign == .minus ? "-0" : "0" }
        if f == f.rounded() && abs(f) < 1e15 {
            return String(Int64(f))
        }
        return String(f)
    }

    /// Replaces each raw U+FEFF at or after byte `start` with the escape
    /// `\ufeff`. Some Foundation versions drop a byte order mark at the
    /// start of every JSON string they read; the escape is read as written.
    /// U+FEFF can only appear inside a string, so the JSON is unchanged.
    private static func escapingByteOrderMarks(_ data: Data, from start: Int) -> Data {
        let bytes = [UInt8](data)
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if i >= start, i + 2 < bytes.count, bytes[i] == bom[0], bytes[i + 1] == bom[1], bytes[i + 2] == bom[2] {
                out += Array("\\ufeff".utf8)
                i += 3
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return Data(out)
    }

    // MARK: - Decoding

    /// Decodes a value from tagged JSON data.
    static func decode(_ data: Data) throws -> TOMLValue {
        let options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
        // A byte order mark at the very start belongs to the document.
        guard let json = try? JSONSerialization.jsonObject(
            with: escapingByteOrderMarks(data, from: 1), options: options
        ) else {
            throw TOMLError(message: "invalid tagged JSON")
        }
        return try value(from: json)
    }

    private static func checkDepth(_ depth: Int) throws {
        if depth > TOML.defaultMaxDepth {
            throw TOMLError(
                message: "nesting depth exceeds the limit of \(TOML.defaultMaxDepth)",
                kind: .limitExceeded
            )
        }
    }

    /// Builds a value from parsed JSON. `depth` is the value's nesting
    /// level, with the document root at 0, as the serializer counts.
    private static func value(from json: Any, depth: Int = 0) throws -> TOMLValue {
        if let dict = json as? [String: Any] {
            // A tagged scalar.
            if let type = dict["type"] as? String {
                return try scalar(type: type, dict: dict)
            }
            // A table.
            try checkDepth(depth)
            var table: [String: TOMLValue] = [:]
            for (key, v) in dict {
                table[key] = try value(from: v, depth: depth + 1)
            }
            return .table(table)
        }
        if let array = json as? [Any] {
            try checkDepth(depth)
            return .array(try array.map { try value(from: $0, depth: depth + 1) })
        }
        throw TOMLError(message: "unexpected tagged JSON value")
    }

    private static func scalar(type: String, dict: [String: Any]) throws -> TOMLValue {
        switch type {
        case "string":
            guard let s = dict["value"] as? String else { throw bad() }
            return .string(s)
        case "integer":
            guard let s = dict["value"] as? String, let i = Int64(s) else { throw bad() }
            return .integer(i)
        case "float":
            guard let s = dict["value"] as? String, let f = parseFloatString(s) else { throw bad() }
            return .float(f)
        case "bool":
            // The toml-test harness stores booleans as the strings "true"/
            // "false"; accept a JSON boolean too for robustness.
            if let b = dict["value"] as? Bool {
                return .bool(b)
            }
            guard let s = dict["value"] as? String else { throw bad() }
            if s == "true" { return .bool(true) }
            if s == "false" { return .bool(false) }
            throw bad()
        case "datetime":
            guard let s = dict["value"] as? String else { throw bad() }
            return .dateTime(s)
        case "datetime-local":
            guard let s = dict["value"] as? String else { throw bad() }
            return .localDateTime(s)
        case "date-local":
            guard let s = dict["value"] as? String else { throw bad() }
            return .localDate(s)
        case "time-local":
            guard let s = dict["value"] as? String else { throw bad() }
            return .localTime(s)
        default:
            throw bad()
        }
    }

    private static func parseFloatString(_ s: String) -> Double? {
        switch s {
        case "inf", "+inf", "infinity": return .infinity
        case "-inf", "-infinity": return -.infinity
        case "nan", "+nan", "-nan": return .nan
        default:
            // Only plain decimal numbers; Double(_:) also reads hex and
            // other spellings.
            guard s.utf8.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || [0x2B, 0x2D, 0x2E, 0x45, 0x65].contains($0) })
            else { return nil }
            return Double(s)
        }
    }

    private static func bad() -> TOMLError {
        TOMLError(message: "malformed tagged JSON scalar")
    }
}
