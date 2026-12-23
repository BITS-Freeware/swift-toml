import Foundation

/// Decodes `Decodable` types from a TOML 1.0 document.
///
/// Dates are decoded according to `dateDecodingStrategy`. TOML has no null,
/// so `decodeNil` always reports `false` and missing keys are only allowed
/// for optional properties.
public struct TOMLDecoder {
    public enum DateDecodingStrategy {
        /// Parses any of the four TOML date forms. Offset date-times use
        /// their offset; local forms use the current time zone.
        case iso8601
        /// Parses the date string with a `DateFormatter` format.
        case formatted(String)
        /// Parses the date string with a custom closure.
        case custom((String) throws -> Date)
    }

    public enum KeyDecodingStrategy {
        case useDefaultKeys
        /// Lowercases incoming table keys before matching property names.
        case convertAllKeysToLowercase
    }

    public init() {}

    public var dateDecodingStrategy: DateDecodingStrategy = .iso8601
    public var keyDecodingStrategy: KeyDecodingStrategy = .useDefaultKeys

    /// Parses `data` as TOML and decodes a value of `type` from it.
    public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let value = try TOML.parse(data)
        return try T(from: TOMLDecodingContext(value: value, decoder: self, keyPath: []))
    }
}

// MARK: - Decoder context

/// The `Decoder` handed to `Decodable` types. Each container is rooted at
/// one `TOMLValue` in the parsed tree.
final class TOMLDecodingContext: Decoder {
    let value: TOMLValue
    let decoder: TOMLDecoder
    let keyPath: [String]

    init(value: TOMLValue, decoder: TOMLDecoder, keyPath: [String]) {
        self.value = value
        self.decoder = decoder
        self.keyPath = keyPath
    }

    var pathDescription: String {
        keyPath.isEmpty ? "root" : keyPath.joined(separator: ".")
    }

    var codingPath: [CodingKey] {
        keyPath.map { TOMLKey(stringValue: $0) }
    }

    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    func mismatch(expected: String, found: String) -> TOMLError {
        TOMLError(message: "expected \(expected), found \(found) at \(pathDescription)")
    }

    /// Decodes the value as a `Date` if it is a TOML date type; returns `nil` otherwise.
    func decodeDateValue() throws -> Date? {
        switch value {
        case .dateTime(let s):
            return try decoder.dateDecodingStrategy.decode(kind: "datetime", string: s, at: pathDescription)
        case .localDateTime(let s):
            return try decoder.dateDecodingStrategy.decode(kind: "local-datetime", string: s, at: pathDescription)
        case .localDate(let s):
            return try decoder.dateDecodingStrategy.decode(kind: "local-date", string: s, at: pathDescription)
        case .localTime(let s):
            return try decoder.dateDecodingStrategy.decode(kind: "local-time", string: s, at: pathDescription)
        default:
            return nil
        }
    }

    /// Decodes a string value as a `URL`; returns `nil` for any other value,
    /// so that `URL`'s own table form (written by 0.1.0) still decodes.
    func decodeURLValue() throws -> URL? {
        guard case .string(let s) = value else { return nil }
        guard let url = URL(string: s) else {
            throw mismatch(expected: "URL", found: "string \(s.debugDescription)")
        }
        return url
    }

    func childContext(key: String) -> TOMLDecodingContext {
        TOMLDecodingContext(value: value, decoder: decoder, keyPath: keyPath + [key])
    }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard case .table(let table) = value else {
            throw mismatch(expected: "table", found: TOMLValueTypeName.name(of: value))
        }
        return KeyedDecodingContainer(TOMLKeyedContainer<Key>(table: table, context: self))
    }

    func unkeyedContainer() throws -> UnkeyedDecodingContainer {
        guard case .array(let array) = value else {
            throw mismatch(expected: "array", found: TOMLValueTypeName.name(of: value))
        }
        return TOMLUnkeyedContainer(array: array, context: self)
    }

    func singleValueContainer() throws -> SingleValueDecodingContainer {
        TOMLSingleValueContainer(context: self)
    }
}

/// The human-readable name of a value's type, for error messages.
enum TOMLValueTypeName {
    static func name(of value: TOMLValue) -> String {
        switch value {
        case .string: return "string"
        case .integer: return "integer"
        case .float: return "float"
        case .bool: return "bool"
        case .dateTime: return "date-time"
        case .localDateTime: return "local date-time"
        case .localDate: return "local date"
        case .localTime: return "local time"
        case .array: return "array"
        case .table: return "table"
        }
    }
}

// MARK: - Keyed container

struct TOMLKeyedContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let table: [String: TOMLValue]
    let context: TOMLDecodingContext

    init(table: [String: TOMLValue], context: TOMLDecodingContext) {
        switch context.decoder.keyDecodingStrategy {
        case .useDefaultKeys:
            self.table = table
        case .convertAllKeysToLowercase:
            var t: [String: TOMLValue] = [:]
            for (k, v) in table { t[k.lowercased()] = v }
            self.table = t
        }
        self.context = context
    }

    var allKeys: [Key] {
        table.keys.compactMap { Key(stringValue: $0) }
    }

    var codingPath: [CodingKey] {
        context.codingPath
    }

    func contains(_ key: Key) -> Bool {
        table[key.stringValue] != nil
    }

    func decodeNil(forKey key: Key) throws -> Bool {
        // TOML has no null.
        false
    }

    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        guard let v = table[key.stringValue] else {
            throw TOMLError(message: "missing key \"\(key.stringValue)\" at \(context.pathDescription)")
        }
        let child = TOMLDecodingContext(value: v, decoder: context.decoder, keyPath: context.keyPath + [key.stringValue])
        // The standard library's `Date` conformance is compiled against the
        // `SingleValueDecodingContainer` protocol, so `Date(from: child)`
        // dispatches `container.decode(Date.self)` through the generic
        // witness, which re-enters and recurses. Intercept `Date` here and
        // decode the TOML date value directly.
        if T.self == Date.self {
            guard let date = try child.decodeDateValue() else {
                throw child.mismatch(expected: "date", found: TOMLValueTypeName.name(of: v))
            }
            return date as! T
        }
        if T.self == URL.self, let url = try child.decodeURLValue() { return url as! T }
        return try T(from: child)
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type,
        forKey key: Key
    ) throws -> KeyedDecodingContainer<NestedKey> {
        guard let v = table[key.stringValue] else {
            throw TOMLError(message: "missing key \"\(key.stringValue)\" at \(context.pathDescription)")
        }
        guard case .table(let nested) = v else {
            throw context.mismatch(expected: "table", found: TOMLValueTypeName.name(of: v))
        }
        return KeyedDecodingContainer(TOMLKeyedContainer<NestedKey>(
            table: nested,
            context: TOMLDecodingContext(value: v, decoder: context.decoder, keyPath: context.keyPath + [key.stringValue])
        ))
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> UnkeyedDecodingContainer {
        guard let v = table[key.stringValue] else {
            throw TOMLError(message: "missing key \"\(key.stringValue)\" at \(context.pathDescription)")
        }
        guard case .array(let nested) = v else {
            throw context.mismatch(expected: "array", found: TOMLValueTypeName.name(of: v))
        }
        return TOMLUnkeyedContainer(
            array: nested,
            context: TOMLDecodingContext(value: v, decoder: context.decoder, keyPath: context.keyPath + [key.stringValue])
        )
    }

    func superDecoder() throws -> Decoder {
        context
    }

    func superDecoder(forKey key: Key) throws -> Decoder {
        guard let v = table[key.stringValue] else {
            throw TOMLError(message: "missing key \"\(key.stringValue)\" at \(context.pathDescription)")
        }
        return TOMLDecodingContext(value: v, decoder: context.decoder, keyPath: context.keyPath + [key.stringValue])
    }
}

// MARK: - Unkeyed container

final class TOMLUnkeyedContainer: UnkeyedDecodingContainer {
    let array: [TOMLValue]
    let context: TOMLDecodingContext
    var index = 0

    init(array: [TOMLValue], context: TOMLDecodingContext) {
        self.array = array
        self.context = context
    }

    var count: Int? { array.count }
    var isAtEnd: Bool { index >= array.count }
    var currentIndex: Int { index }

    var codingPath: [CodingKey] { [] }

    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    private func child(at i: Int) -> TOMLDecodingContext {
        TOMLDecodingContext(
            value: array[i],
            decoder: context.decoder,
            keyPath: context.keyPath + ["[\(i)]"]
        )
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        defer { index += 1 }
        guard index < array.count else {
            throw TOMLError(message: "array index \(index) out of bounds at \(context.pathDescription)")
        }
        let child = child(at: index)
        // Same `Date` intercept as the keyed container: the stdlib `Date`
        // conformance recurses through the generic witness, so decode TOML
        // date values directly.
        if T.self == Date.self {
            guard let date = try child.decodeDateValue() else {
                throw child.mismatch(expected: "date", found: TOMLValueTypeName.name(of: array[index]))
            }
            return date as! T
        }
        if T.self == URL.self, let url = try child.decodeURLValue() { return url as! T }
        return try T(from: child)
    }

    func decodeNil() throws -> Bool {
        defer { index += 1 }
        guard index < array.count else {
            throw TOMLError(message: "array index \(index) out of bounds at \(context.pathDescription)")
        }
        // TOML has no null.
        return false
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type
    ) throws -> KeyedDecodingContainer<NestedKey> {
        defer { index += 1 }
        guard index < array.count, case .table(let nested) = array[index] else {
            throw context.mismatch(expected: "table", found: "array element")
        }
        return KeyedDecodingContainer(TOMLKeyedContainer<NestedKey>(
            table: nested,
            context: child(at: index)
        ))
    }

    func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer {
        defer { index += 1 }
        guard index < array.count, case .array(let nested) = array[index] else {
            throw context.mismatch(expected: "array", found: "array element")
        }
        return TOMLUnkeyedContainer(array: nested, context: child(at: index))
    }

    /// The next element, as `TOMLEncoder` writes it.
    func superDecoder() throws -> Decoder {
        defer { index += 1 }
        guard index < array.count else {
            throw TOMLError(message: "array index \(index) out of bounds at \(context.pathDescription)")
        }
        return child(at: index)
    }
}

// MARK: - Single-value container

struct TOMLSingleValueContainer: SingleValueDecodingContainer {
    let context: TOMLDecodingContext

    var codingPath: [CodingKey] { [] }

    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    func decode(_ type: Bool.Type) throws -> Bool {
        guard case .bool(let b) = context.value else {
            throw context.mismatch(expected: "bool", found: TOMLValueTypeName.name(of: context.value))
        }
        return b
    }

    func decode(_ type: String.Type) throws -> String {
        guard case .string(let s) = context.value else {
            throw context.mismatch(expected: "string", found: TOMLValueTypeName.name(of: context.value))
        }
        return s
    }

    // Fixed-width integers all decode through the value's integer case.
    private func integer() throws -> Int64 {
        guard case .integer(let i) = context.value else {
            throw context.mismatch(expected: "integer", found: TOMLValueTypeName.name(of: context.value))
        }
        return i
    }

    func decode(_ type: Int8.Type) throws -> Int8 {
        let i = try integer()
        guard let r = Int8(exactly: i) else {
            throw context.mismatch(expected: "Int8", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: Int16.Type) throws -> Int16 {
        let i = try integer()
        guard let r = Int16(exactly: i) else {
            throw context.mismatch(expected: "Int16", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: Int32.Type) throws -> Int32 {
        let i = try integer()
        guard let r = Int32(exactly: i) else {
            throw context.mismatch(expected: "Int32", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: Int64.Type) throws -> Int64 {
        try integer()
    }

    // The platform-native `Int`/`UInt` are distinct types from `Int64`/`UInt64`
    // in overload resolution, so they need their own concrete decoders; without
    // them they fall through to the generic `decode<T>` and recurse forever.
    func decode(_ type: Int.Type) throws -> Int {
        let i = try integer()
        guard let r = Int(exactly: i) else {
            throw context.mismatch(expected: "Int", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: UInt.Type) throws -> UInt {
        let i = try integer()
        guard i >= 0, let r = UInt(exactly: i) else {
            throw context.mismatch(expected: "unsigned integer", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: UInt8.Type) throws -> UInt8 {
        let i = try integer()
        guard let r = UInt8(exactly: i) else {
            throw context.mismatch(expected: "UInt8", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: UInt16.Type) throws -> UInt16 {
        let i = try integer()
        guard let r = UInt16(exactly: i) else {
            throw context.mismatch(expected: "UInt16", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: UInt32.Type) throws -> UInt32 {
        let i = try integer()
        guard let r = UInt32(exactly: i) else {
            throw context.mismatch(expected: "UInt32", found: "integer \(i)")
        }
        return r
    }

    func decode(_ type: UInt64.Type) throws -> UInt64 {
        let i = try integer()
        guard i >= 0, let r = UInt64(exactly: i) else {
            throw context.mismatch(expected: "unsigned integer", found: "integer \(i)")
        }
        return r
    }

    private func float() throws -> Double {
        switch context.value {
        case .float(let f): return f
        case .integer(let i): return Double(i)
        default:
            throw context.mismatch(expected: "float", found: TOMLValueTypeName.name(of: context.value))
        }
    }

    func decode(_ type: Float.Type) throws -> Float {
        let d = try float()
        let f = Float(d)
        // A finite value beyond Float's range would silently become infinity.
        if f.isInfinite && d.isFinite {
            throw context.mismatch(expected: "Float", found: "float \(d)")
        }
        return f
    }

    func decode(_ type: Double.Type) throws -> Double {
        try float()
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        // The standard library's `Date` conformance is compiled against the
        // `SingleValueDecodingContainer` protocol, so its `container.decode(Date.self)`
        // dispatches through this generic witness (not the concrete
        // `decode(_ type: Date.Type)`). Without this guard, `Date(from: context)`
        // re-enters here and recurses forever. Route `Date` to the TOML date
        // decoders directly.
        if type == Date.self {
            return try decodeDate() as! T
        }
        if type == URL.self, let url = try context.decodeURLValue() { return url as! T }
        // Let the type drive its own decoding (e.g. enums).
        return try T(from: context)
    }

    func decode(_ type: Date.Type) throws -> Date {
        try decodeDate()
    }

    func decodeNil() -> Bool {
        false
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type
    ) throws -> KeyedDecodingContainer<NestedKey> {
        guard case .table(let table) = context.value else {
            throw context.mismatch(expected: "table", found: TOMLValueTypeName.name(of: context.value))
        }
        return KeyedDecodingContainer(TOMLKeyedContainer<NestedKey>(table: table, context: context))
    }

    func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer {
        guard case .array(let array) = context.value else {
            throw context.mismatch(expected: "array", found: TOMLValueTypeName.name(of: context.value))
        }
        return TOMLUnkeyedContainer(array: array, context: context)
    }

    func superDecoder() throws -> Decoder {
        context
    }

    func decodeDate() throws -> Date {
        guard let (kind, s) = dateParts(of: context.value) else {
            throw context.mismatch(expected: "date", found: TOMLValueTypeName.name(of: context.value))
        }
        return try context.decoder.dateDecodingStrategy.decode(kind: kind, string: s, at: context.pathDescription)
    }

    private func dateParts(of value: TOMLValue) -> ((String, String)?) {
        switch value {
        case .dateTime(let s): return ("datetime", s)
        case .localDateTime(let s): return ("local-datetime", s)
        case .localDate(let s): return ("local-date", s)
        case .localTime(let s): return ("local-time", s)
        default: return nil
        }
    }
}

// MARK: - Date decoding

extension TOMLDecoder.DateDecodingStrategy {
    func decode(kind: String, string: String, at path: String) throws -> Date {
        switch self {
        case .iso8601:
            return try TOMLDateParsing.iso8601(kind: kind, string: string, at: path)
        case .formatted(let format):
            return try TOMLDateParsing.formatted(format: format, string: string, at: path)
        case .custom(let closure):
            return try closure(string)
        }
    }
}

enum TOMLDateParsing {
    /// Parses any of the four TOML date forms under the default strategy.
    /// Local forms are read in `timeZone`.
    static func iso8601(
        kind: String, string original: String, at path: String, timeZone: TimeZone = .current
    ) throws -> Date {
        // Values keep every fractional digit as written; the formatters
        // read milliseconds, so hand them exactly three digits. They do not
        // read a leap second (`:60`, which TOML allows), so hand them the
        // second before it and add one.
        var string = millisecondFraction(original)
        var leapSecond: TimeInterval = 0
        if let range = string.range(of: ":60"), string[..<range.lowerBound].contains(":") {
            string.replaceSubrange(range, with: ":59")
            leapSecond = 1
        }
        guard let date = parse(string, kind: kind, timeZone: timeZone) else {
            throw TOMLError(message: "cannot parse date \"\(original)\" at \(path)")
        }
        return date.addingTimeInterval(leapSecond)
    }

    private static func parse(_ string: String, kind: String, timeZone: TimeZone) -> Date? {
        let formats: [String]
        switch kind {
        case "datetime":
            // Offset date-time: RFC 3339 with an explicit offset.
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = formatter.date(from: string) { return d }
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: string)
        case "local-datetime": formats = ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS"]
        case "local-date": formats = ["yyyy-MM-dd"]
        case "local-time": formats = ["HH:mm:ss", "HH:mm:ss.SSS"]
        default: return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        // The text is already validated. A strict formatter would only add
        // failures for times that a daylight-saving change skips, which
        // includes midnight, and so whole dates, in some time zones.
        formatter.isLenient = true
        formatter.dateFormat = formats[string.contains(".") ? 1 : 0]
        return formatter.date(from: string)
    }

    /// Pads or truncates (never rounds, as TOML requires) the fractional
    /// seconds of a date or time to exactly three digits.
    static func millisecondFraction(_ text: String) -> String {
        guard let dot = text.firstIndex(of: ".") else { return text }
        let start = text.index(after: dot)
        let end = text[start...].firstIndex { !("0"..."9").contains($0) } ?? text.endIndex
        var digits = String(text[start..<end].prefix(3))
        while digits.count < 3 { digits += "0" }
        return String(text[..<start]) + digits + String(text[end...])
    }

    static func formatted(format: String, string: String, at path: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        guard let d = formatter.date(from: string) else {
            throw TOMLError(message: "cannot parse date \"\(string)\" with format \"\(format)\" at \(path)")
        }
        return d
    }
}

// MARK: - Coding key

struct TOMLKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}
