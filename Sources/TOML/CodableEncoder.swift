import Foundation

/// Encodes `Encodable` types to a TOML 1.0 document.
///
/// The encoded document is a top-level table: the value must encode as a
/// keyed container (or a single value that is a table). Dates are encoded
/// according to `dateEncodingStrategy`.
public struct TOMLEncoder {
    public enum DateEncodingStrategy {
        /// Emits an offset date-time in UTC (the only TOML form that
        /// round-trips a `Date` unambiguously).
        case iso8601
        /// Formats the date with a `DateFormatter` format.
        case formatted(String)
        /// Formats the date with a custom closure.
        case custom((Date) throws -> String)
    }

    public enum KeyEncodingStrategy {
        case useDefaultKeys
        /// Uppercases outgoing table keys.
        case convertAllKeysToUppercase
    }

    public init() {}

    public var dateEncodingStrategy: DateEncodingStrategy = .iso8601
    public var keyEncodingStrategy: KeyEncodingStrategy = .useDefaultKeys

    /// Encodes `value` and serializes it as a TOML document.
    public func encode<T: Encodable>(_ value: T) throws -> Data {
        let root = TOMLEncodingNode()
        let context = TOMLEncodingContext(encoder: self, node: root, keyPath: [])
        try context.encode(value)
        guard let v = try root.value(at: []) else {
            throw TOMLError(message: "encoded value produced no output")
        }
        guard case .table = v else {
            throw TOMLError(message: "top-level encoded value must be a table")
        }
        return try TOMLSerializer.encode(v)
    }
}

// MARK: - Encoding tree

/// A mutable node of the tree that the containers write into.
///
/// Containers hold a reference to the node they fill, so a nested container
/// can be written to at any time and in any order, and adding an element
/// never copies the elements already there. `value(at:)` turns the finished
/// tree into a `TOMLValue`.
final class TOMLEncodingNode {
    enum Content {
        /// Nothing was encoded, or the encoded value was nil.
        case none
        case value(TOMLValue)
        case table
        case array
    }

    private(set) var content: Content = .none
    private var children: [String: TOMLEncodingNode] = [:]
    private(set) var elements: [TOMLEncodingNode] = []

    func set(_ value: TOMLValue?) {
        content = value.map(Content.value) ?? .none
    }

    /// Makes this node a table. A container requested twice shares its
    /// contents, as `Encoder` requires.
    func becomeTable() {
        if case .table = content { return }
        content = .table
    }

    func becomeArray() {
        if case .array = content { return }
        content = .array
    }

    /// The node for `key`, new unless `reusing` finds one already there.
    func child(_ key: String, reusing: Bool = false) -> TOMLEncodingNode {
        if reusing, let existing = children[key] { return existing }
        let node = TOMLEncodingNode()
        children[key] = node
        return node
    }

    func removeChild(_ key: String) {
        children[key] = nil
    }

    func append() -> TOMLEncodingNode {
        let node = TOMLEncodingNode()
        elements.append(node)
        return node
    }

    /// The finished value, or nil when nothing was encoded. TOML has no
    /// null: a table leaves out a key without a value, and an array cannot
    /// hold such an element, so that throws.
    func value(at path: [String]) throws -> TOMLValue? {
        switch content {
        case .none:
            return nil
        case .value(let value):
            return value
        case .table:
            var table: [String: TOMLValue] = [:]
            table.reserveCapacity(children.count)
            for (key, node) in children {
                table[key] = try node.value(at: path + [key])
            }
            return .table(table)
        case .array:
            return .array(try elements.enumerated().map { index, node in
                guard let value = try node.value(at: path + ["[\(index)]"]) else {
                    let place = path.isEmpty ? "root" : path.joined(separator: ".")
                    throw TOMLError(message: "no value encoded at index \(index) in \(place)")
                }
                return value
            })
        }
    }
}

// MARK: - Encoder context

/// The `Encoder` handed to `Encodable` types. It writes into one node.
final class TOMLEncodingContext: Encoder {
    let encoder: TOMLEncoder
    let node: TOMLEncodingNode
    let keyPath: [String]

    init(encoder: TOMLEncoder, node: TOMLEncodingNode, keyPath: [String]) {
        self.encoder = encoder
        self.node = node
        self.keyPath = keyPath
    }

    var codingPath: [CodingKey] {
        keyPath.map { TOMLKey(stringValue: $0) }
    }

    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    /// Encodes a value into this context's node.
    ///
    /// `Date` and `URL` are intercepted: their own `encode(to:)` would write
    /// a number of seconds and a table, not a TOML date and a string.
    func encode<T: Encodable>(_ value: T) throws {
        if let date = value as? Date, T.self == Date.self {
            node.set(try encoder.dateEncodingStrategy.encode(date))
        } else if let url = value as? URL, T.self == URL.self {
            node.set(.string(url.absoluteString))
        } else {
            try value.encode(to: self)
        }
    }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        KeyedEncodingContainer(TOMLKeyedEncodingContainer<Key>(context: self))
    }

    func unkeyedContainer() -> UnkeyedEncodingContainer {
        TOMLUnkeyedEncodingContainer(context: self)
    }

    func singleValueContainer() -> SingleValueEncodingContainer {
        TOMLSingleValueEncodingContainer(context: self)
    }
}

// MARK: - Keyed container

struct TOMLKeyedEncodingContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let context: TOMLEncodingContext

    init(context: TOMLEncodingContext) {
        self.context = context
        context.node.becomeTable()
    }

    var codingPath: [CodingKey] { context.codingPath }

    private func keyName(_ key: CodingKey) -> String {
        switch context.encoder.keyEncodingStrategy {
        case .useDefaultKeys: return key.stringValue
        case .convertAllKeysToUppercase: return key.stringValue.uppercased()
        }
    }

    private func child(_ key: Key, reusing: Bool = false) -> TOMLEncodingContext {
        TOMLEncodingContext(
            encoder: context.encoder,
            node: context.node.child(keyName(key), reusing: reusing),
            keyPath: context.keyPath + [key.stringValue]
        )
    }

    func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
        try child(key).encode(value)
    }

    func encodeNil(forKey key: Key) throws {
        // TOML has no null: omit the key.
        context.node.removeChild(keyName(key))
    }

    func encodeIfPresent<T: Encodable>(_ value: T?, forKey key: Key) throws {
        guard let v = value else { return }
        try encode(v, forKey: key)
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type,
        forKey key: Key
    ) -> KeyedEncodingContainer<NestedKey> {
        child(key, reusing: true).container(keyedBy: type)
    }

    func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer {
        child(key, reusing: true).unkeyedContainer()
    }

    /// Super keys merge into this table, as `TOMLDecoder` reads them.
    func superEncoder() -> Encoder {
        context
    }

    func superEncoder(forKey key: Key) -> Encoder {
        child(key)
    }
}

// MARK: - Unkeyed container

struct TOMLUnkeyedEncodingContainer: UnkeyedEncodingContainer {
    let context: TOMLEncodingContext

    init(context: TOMLEncodingContext) {
        self.context = context
        context.node.becomeArray()
    }

    var count: Int { context.node.elements.count }

    var codingPath: [CodingKey] { context.codingPath }

    private func child() -> TOMLEncodingContext {
        let path = context.keyPath + ["[\(count)]"]
        return TOMLEncodingContext(encoder: context.encoder, node: context.node.append(), keyPath: path)
    }

    func encode<T: Encodable>(_ value: T) throws {
        try child().encode(value)
    }

    func encodeNil() throws {
        // TOML has no null: use an empty string placeholder.
        child().node.set(.string(""))
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type
    ) -> KeyedEncodingContainer<NestedKey> {
        child().container(keyedBy: type)
    }

    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
        child().unkeyedContainer()
    }

    func superEncoder() -> Encoder {
        child()
    }
}

// MARK: - Single-value container

struct TOMLSingleValueEncodingContainer: SingleValueEncodingContainer {
    let context: TOMLEncodingContext

    var codingPath: [CodingKey] { context.codingPath }

    func encodeNil() throws {
        // TOML has no null: omit the value.
        context.node.set(nil)
    }

    func encode<T: Encodable>(_ value: T) throws {
        try context.encode(value)
    }

    func encode(_ value: Bool) throws { context.node.set(.bool(value)) }
    func encode(_ value: String) throws { context.node.set(.string(value)) }
    func encode(_ value: Double) throws { context.node.set(.float(value)) }
    func encode(_ value: Float) throws { context.node.set(.float(Double(value))) }

    // Every fixed-width integer needs its own overload: without one, the
    // generic `encode<T>` above witnesses the requirement, and the
    // integer's own `encode(to:)` calls back into it forever.
    func encode(_ value: Int) throws { try integer(value) }
    func encode(_ value: Int8) throws { try integer(value) }
    func encode(_ value: Int16) throws { try integer(value) }
    func encode(_ value: Int32) throws { try integer(value) }
    func encode(_ value: Int64) throws { try integer(value) }
    func encode(_ value: UInt) throws { try integer(value) }
    func encode(_ value: UInt8) throws { try integer(value) }
    func encode(_ value: UInt16) throws { try integer(value) }
    func encode(_ value: UInt32) throws { try integer(value) }
    func encode(_ value: UInt64) throws { try integer(value) }

    /// TOML integers are signed 64-bit; larger unsigned values throw.
    private func integer<T: BinaryInteger>(_ value: T) throws {
        guard let i = Int64(exactly: value) else {
            throw TOMLError(message: "integer \(value) does not fit in a 64-bit signed TOML integer")
        }
        context.node.set(.integer(i))
    }
}

// MARK: - Date encoding

extension TOMLEncoder.DateEncodingStrategy {
    /// Encodes a date into the `TOMLValue` the strategy produces. `.iso8601`
    /// yields a bare date token (`.dateTime`); `.formatted` and `.custom`
    /// yield a quoted string, since their output is not guaranteed to be a
    /// valid TOML date.
    func encode(_ date: Date) throws -> TOMLValue {
        switch self {
        case .iso8601:
            return .dateTime(TOMLDateFormatting.iso8601UTC(date))
        case .formatted(let format):
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            return .string(formatter.string(from: date))
        case .custom(let closure):
            return .string(try closure(date))
        }
    }
}

enum TOMLDateFormatting {
    /// Formats a date as an offset date-time in UTC. Fractional seconds are
    /// included only when the date has a sub-second component, so whole-second
    /// dates emit the compact form `1979-05-27T07:32:00Z` and sub-second dates
    /// emit `2024-03-01T12:34:56.789Z`.
    static func iso8601UTC(_ date: Date) -> String {
        let hasFraction = date.timeIntervalSince1970
            .truncatingRemainder(dividingBy: 1) != 0
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = hasFraction
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
