import Foundation

/// Encodes and decodes the tagged JSON format used by the toml-test harness.
///
/// Each scalar is `{"type": <name>, "value": <value>}`. A table is a JSON
/// object mapping keys to tagged values; an array is a JSON array of tagged
/// values.
enum TaggedJSON {
    // MARK: - Encoding

    /// Encodes a value as tagged JSON text.
    ///
    /// The JSON is written here rather than by `JSONSerialization`, because
    /// Foundation versions differ in how they treat U+FEFF at the start of a
    /// string. Keys are sorted, slashes are not escaped, and U+FEFF is always
    /// written as the escape `\ufeff`.
    static func encode(_ value: TOMLValue) throws -> String {
        var out = ""
        try write(value, depth: 0, to: &out)
        return out
    }

    /// Writes a value as tagged JSON. `depth` is the value's nesting level,
    /// with the document root at 0.
    private static func write(_ value: TOMLValue, depth: Int, to out: inout String) throws {
        switch value {
        case .table(let table):
            try checkDepth(depth)
            out += "{"
            var first = true
            for key in table.keys.sorted() {
                if !first { out += "," }
                first = false
                writeString(key, to: &out)
                out += ":"
                try write(table[key]!, depth: depth + 1, to: &out)
            }
            out += "}"
        case .array(let array):
            try checkDepth(depth)
            out += "["
            for (i, v) in array.enumerated() {
                if i > 0 { out += "," }
                try write(v, depth: depth + 1, to: &out)
            }
            out += "]"
        case .string(let s): writeTag("string", s, to: &out)
        case .integer(let i): writeTag("integer", String(i), to: &out)
        case .float(let f): writeTag("float", floatString(f), to: &out)
        case .bool(let b):
            // Bool value is a JSON boolean, not a string.
            out += b ? #"{"type":"bool","value":true}"# : #"{"type":"bool","value":false}"#
        case .dateTime(let s): writeTag("datetime", s, to: &out)
        case .localDateTime(let s): writeTag("datetime-local", s, to: &out)
        case .localDate(let s): writeTag("date-local", s, to: &out)
        case .localTime(let s): writeTag("time-local", s, to: &out)
        }
    }

    private static func writeTag(_ type: String, _ value: String, to out: inout String) {
        out += #"{"type":""# + type + #"","value":"#
        writeString(value, to: &out)
        out += "}"
    }

    /// Writes a JSON string literal.
    private static func writeString(_ s: String, to out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\u{FEFF}": out += "\\ufeff"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    let hex = String(scalar.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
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

    // MARK: - Decoding

    /// Decodes a value from tagged JSON data.
    ///
    /// Some Foundation versions drop U+FEFF at the start of every JSON
    /// string they read, even when it is written as an escape. So each
    /// U+FEFF inside a string, raw or escaped, is first swapped for a
    /// private-use scalar that the input does not contain, and swapped back
    /// once Foundation has parsed the JSON.
    static func decode(_ data: Data) throws -> TOMLValue {
        var body = data
        // A byte order mark at the very start belongs to the document.
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        guard let text = String(data: body, encoding: .utf8) else {
            throw TOMLError(message: "invalid tagged JSON")
        }
        let present = Set(text.unicodeScalars.lazy.map(\.value).filter { $0 >= 0xF0000 && $0 <= 0xF00FF })
        guard let stand = (0xF0000...0xF00FF).first(where: { !present.contains($0) }).flatMap(Unicode.Scalar.init)
        else { throw TOMLError(message: "invalid tagged JSON") }
        let swapped = replacingByteOrderMarks(in: text, with: stand)
        let options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
        guard let json = try? JSONSerialization.jsonObject(with: Data(swapped.utf8), options: options) else {
            throw TOMLError(message: "invalid tagged JSON")
        }
        let restore: (String) -> String = { s in
            guard s.unicodeScalars.contains(stand) else { return s }
            var r = String.UnicodeScalarView()
            for c in s.unicodeScalars { r.append(c == stand ? "\u{FEFF}" : c) }
            return String(r)
        }
        return try value(from: json, restore: restore)
    }

    /// Replaces each raw U+FEFF, and each `\uFEFF` escape (in either case),
    /// with `stand`. U+FEFF and backslashes can only appear inside strings
    /// in valid JSON, so nothing outside strings changes.
    private static func replacingByteOrderMarks(in text: String, with stand: Unicode.Scalar) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == "\u{FEFF}" {
                out.append(stand)
                i += 1
            } else if c == "\\", i + 1 < scalars.count {
                if scalars[i + 1] == "u", i + 5 < scalars.count,
                   String(String.UnicodeScalarView(scalars[(i + 2)...(i + 5)])).lowercased() == "feff" {
                    out.append(stand)
                    i += 6
                } else {
                    // Any other escape, including an escaped backslash.
                    out.append(c)
                    out.append(scalars[i + 1])
                    i += 2
                }
            } else {
                out.append(c)
                i += 1
            }
        }
        return String(out)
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
    private static func value(from json: Any, depth: Int = 0, restore: (String) -> String) throws -> TOMLValue {
        if let dict = json as? [String: Any] {
            // A tagged scalar.
            if let type = dict["type"] as? String {
                return try scalar(type: type, dict: dict, restore: restore)
            }
            // A table.
            try checkDepth(depth)
            var table: [String: TOMLValue] = [:]
            for (key, v) in dict {
                table[restore(key)] = try value(from: v, depth: depth + 1, restore: restore)
            }
            return .table(table)
        }
        if let array = json as? [Any] {
            try checkDepth(depth)
            return .array(try array.map { try value(from: $0, depth: depth + 1, restore: restore) })
        }
        throw TOMLError(message: "unexpected tagged JSON value")
    }

    private static func scalar(type: String, dict: [String: Any], restore: (String) -> String) throws -> TOMLValue {
        switch type {
        case "string":
            guard let s = dict["value"] as? String else { throw bad() }
            return .string(restore(s))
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
            return .dateTime(restore(s))
        case "datetime-local":
            guard let s = dict["value"] as? String else { throw bad() }
            return .localDateTime(restore(s))
        case "date-local":
            guard let s = dict["value"] as? String else { throw bad() }
            return .localDate(restore(s))
        case "time-local":
            guard let s = dict["value"] as? String else { throw bad() }
            return .localTime(restore(s))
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
