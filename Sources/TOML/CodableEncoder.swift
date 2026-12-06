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
        let slot = TOMLValueSlot()
        let context = TOMLEncodingContext(encoder: self, slot: slot, keyPath: [])
        try value.encode(to: context)
        guard let v = slot.value else {
            throw TOMLError(message: "encoded value produced no output")
        }
        guard case .table = v else {
            throw TOMLError(message: "top-level encoded value must be a table")
        }
        return try TOMLSerializer.encode(v)
    }
}

// MARK: - Value slot

/// A mutable slot that a container writes its `TOMLValue` into.
final class TOMLValueSlot {
    var value: TOMLValue?
    /// Called after the value is set, so a parent can merge it into its own
    /// table.
    var onCommit: ((TOMLValue?) -> Void)?
}

// MARK: - Encoder context

/// The `Encoder` handed to `Encodable` types.
final class TOMLEncodingContext: Encoder {
    let encoder: TOMLEncoder
    let slot: TOMLValueSlot
    let keyPath: [String]
    /// When set (super encoding), containers reuse this storage so super
    /// keys merge into the same table/array.
    var keyedStorage: TOMLKeyedStorage?
    var unkeyedStorage: TOMLUnkeyedStorage?

    init(encoder: TOMLEncoder, slot: TOMLValueSlot, keyPath: [String]) {
        self.encoder = encoder
        self.slot = slot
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

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        if let existing = keyedStorage {
            return KeyedEncodingContainer(TOMLKeyedEncodingContainer<Key>(storage: existing))
        }
        let storage = TOMLKeyedStorage(encoder: encoder, keyPath: keyPath, slot: slot)
        keyedStorage = storage
        return KeyedEncodingContainer(TOMLKeyedEncodingContainer<Key>(storage: storage))
    }

    func unkeyedContainer() -> UnkeyedEncodingContainer {
        if let existing = unkeyedStorage {
            return TOMLUnkeyedEncodingContainer(storage: existing)
        }
        let storage = TOMLUnkeyedStorage(encoder: encoder, keyPath: keyPath, slot: slot)
        unkeyedStorage = storage
        return TOMLUnkeyedEncodingContainer(storage: storage)
    }

    func singleValueContainer() -> SingleValueEncodingContainer {
        TOMLSingleValueEncodingContainer(context: self)
    }
}

// MARK: - Keyed storage

/// Class-based storage for a keyed container. Nested (super) containers
/// share the same storage so their keys merge into the same table.
final class TOMLKeyedStorage {
    var table: [String: TOMLValue] = [:]
    let encoder: TOMLEncoder
    let keyPath: [String]
    let slot: TOMLValueSlot

    init(encoder: TOMLEncoder, keyPath: [String], slot: TOMLValueSlot) {
        self.encoder = encoder
        self.keyPath = keyPath
        self.slot = slot
    }

    var pathDescription: String {
        keyPath.isEmpty ? "root" : keyPath.joined(separator: ".")
    }

    func commit() {
        slot.value = .table(table)
        slot.onCommit?(slot.value)
    }

    func set<T: Encodable>(_ value: T, forKey key: CodingKey) throws {
        // The standard library's `Date` conformance is compiled against the
        // `SingleValueEncodingContainer` protocol, so `Date.encode(to:)`
        // dispatches through the generic witness and, without the private
        // Foundation `userInfo` flag, falls back to encoding a `Double`
        // timestamp. Intercept `Date` here and encode the TOML date value.
        if T.self == Date.self {
            table[keyName(key)] = try encoder.dateEncodingStrategy.encode(value as! Date)
            commit()
            return
        }
        let childSlot = TOMLValueSlot()
        let child = TOMLEncodingContext(
            encoder: encoder, slot: childSlot, keyPath: keyPath + [key.stringValue]
        )
        try value.encode(to: child)
        guard let v = childSlot.value else {
            throw TOMLError(message: "no value encoded for key \"\(key.stringValue)\" at \(pathDescription)")
        }
        table[keyName(key)] = v
        commit()
    }

    func keyName(_ key: CodingKey) -> String {
        switch encoder.keyEncodingStrategy {
        case .useDefaultKeys: return key.stringValue
        case .convertAllKeysToUppercase: return key.stringValue.uppercased()
        }
    }
}

struct TOMLKeyedEncodingContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let storage: TOMLKeyedStorage

    var codingPath: [CodingKey] {
        storage.keyPath.map { TOMLKey(stringValue: $0) }
    }

    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
        try storage.set(value, forKey: key)
    }

    func encodeNil(forKey key: Key) throws {
        // TOML has no null: omit the key.
        storage.table[storage.keyName(key)] = nil
        storage.commit()
    }

    func encodeIfPresent<T: Encodable>(_ value: T?, forKey key: Key) throws {
        guard let v = value else { return }
        try encode(v, forKey: key)
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type,
        forKey key: Key
    ) -> KeyedEncodingContainer<NestedKey> {
        // Super keys merge into the same table.
        KeyedEncodingContainer(TOMLKeyedEncodingContainer<NestedKey>(storage: storage))
    }

    func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer {
        let childSlot = TOMLValueSlot()
        let childPath = storage.keyPath + [key.stringValue]
        let childStorage = TOMLUnkeyedStorage(encoder: storage.encoder, keyPath: childPath, slot: childSlot)
        // Merge the child array into the parent table when it commits.
        let parent = storage
        childSlot.onCommit = { [weak parent] v in
            guard let parent, let v else { return }
            parent.table[key.stringValue] = v
            parent.commit()
        }
        return TOMLUnkeyedEncodingContainer(storage: childStorage)
    }

    func superEncoder() -> Encoder {
        let ctx = TOMLEncodingContext(encoder: storage.encoder, slot: storage.slot, keyPath: storage.keyPath)
        ctx.keyedStorage = storage
        return ctx
    }

    func superEncoder(forKey key: Key) -> Encoder {
        let childSlot = TOMLValueSlot()
        let child = TOMLEncodingContext(
            encoder: storage.encoder, slot: childSlot, keyPath: storage.keyPath + [key.stringValue]
        )
        let childStorage = TOMLKeyedStorage(encoder: storage.encoder, keyPath: child.keyPath, slot: childSlot)
        child.keyedStorage = childStorage
        let parent = storage
        let name = storage.keyName(key)
        childSlot.onCommit = { [weak parent] v in
            guard let parent, let v else { return }
            parent.table[name] = v
            parent.commit()
        }
        return child
    }
}

// MARK: - Unkeyed storage

final class TOMLUnkeyedStorage {
    var array: [TOMLValue] = []
    let encoder: TOMLEncoder
    let keyPath: [String]
    let slot: TOMLValueSlot

    init(encoder: TOMLEncoder, keyPath: [String], slot: TOMLValueSlot) {
        self.encoder = encoder
        self.keyPath = keyPath
        self.slot = slot
    }

    var pathDescription: String {
        keyPath.isEmpty ? "root" : keyPath.joined(separator: ".")
    }

    func commit() {
        slot.value = .array(array)
        slot.onCommit?(slot.value)
    }

    func append<T: Encodable>(_ value: T) throws {
        let childSlot = TOMLValueSlot()
        let child = TOMLEncodingContext(
            encoder: encoder, slot: childSlot, keyPath: keyPath + ["[\(array.count)]"]
        )
        try value.encode(to: child)
        guard let v = childSlot.value else {
            throw TOMLError(message: "no value encoded at index \(array.count) in \(pathDescription)")
        }
        array.append(v)
        commit()
    }
}

struct TOMLUnkeyedEncodingContainer: UnkeyedEncodingContainer {
    let storage: TOMLUnkeyedStorage

    var count: Int { storage.array.count }
    var currentIndex: Int { storage.array.count }

    var codingPath: [CodingKey] { [] }

    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    func encode<T: Encodable>(_ value: T) throws {
        try storage.append(value)
    }

    func encodeNil() throws {
        // TOML has no null: use an empty string placeholder.
        storage.array.append(.string(""))
        storage.commit()
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type
    ) -> KeyedEncodingContainer<NestedKey> {
        // Reserve a position and write the nested table into it on commit.
        let index = storage.array.count
        storage.array.append(.table([:]))
        let childSlot = TOMLValueSlot()
        let childStorage = TOMLKeyedStorage(
            encoder: storage.encoder, keyPath: storage.keyPath + ["[\(index)]"], slot: childSlot
        )
        let parent = storage
        childSlot.onCommit = { v in
            guard let v else { return }
            parent.array[index] = v
        }
        return KeyedEncodingContainer(TOMLKeyedEncodingContainer<NestedKey>(storage: childStorage))
    }

    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
        let index = storage.array.count
        storage.array.append(.array([]))
        let childSlot = TOMLValueSlot()
        let childStorage = TOMLUnkeyedStorage(
            encoder: storage.encoder, keyPath: storage.keyPath + ["[\(index)]"], slot: childSlot
        )
        let parent = storage
        childSlot.onCommit = { v in
            guard let v else { return }
            parent.array[index] = v
        }
        return TOMLUnkeyedEncodingContainer(storage: childStorage)
    }

    func superEncoder() -> Encoder {
        let ctx = TOMLEncodingContext(encoder: storage.encoder, slot: storage.slot, keyPath: storage.keyPath)
        ctx.unkeyedStorage = storage
        return ctx
    }
}

// MARK: - Single-value container

struct TOMLSingleValueEncodingContainer: SingleValueEncodingContainer {
    let context: TOMLEncodingContext

    var codingPath: [CodingKey] { [] }

    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    func encodeNil() throws {
        // TOML has no null: omit the value.
        context.slot.value = nil
    }

    func encode<T: Encodable>(_ value: T) throws {
        // The standard library's `Date` conformance is compiled against the
        // `SingleValueEncodingContainer` protocol, so `Date.encode(to:)`
        // dispatches `container.encode(date)` through this generic witness
        // (not the concrete `encode(_ value: Date)`), and without the private
        // Foundation `userInfo` flag it falls back to encoding a `Double`
        // timestamp. Intercept `Date` here and encode the TOML date value.
        if T.self == Date.self {
            return try encode(value as! Date)
        }
        let child = TOMLEncodingContext(
            encoder: context.encoder, slot: TOMLValueSlot(), keyPath: context.keyPath
        )
        try value.encode(to: child)
        if let v = child.slot.value {
            context.slot.value = v
        }
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type
    ) -> KeyedEncodingContainer<NestedKey> {
        let storage = TOMLKeyedStorage(
            encoder: context.encoder, keyPath: context.keyPath, slot: context.slot
        )
        context.keyedStorage = storage
        return KeyedEncodingContainer(TOMLKeyedEncodingContainer<NestedKey>(storage: storage))
    }

    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
        let storage = TOMLUnkeyedStorage(
            encoder: context.encoder, keyPath: context.keyPath, slot: context.slot
        )
        context.unkeyedStorage = storage
        return TOMLUnkeyedEncodingContainer(storage: storage)
    }

    func superEncoder() -> Encoder {
        context
    }

    func encode(_ value: Bool) throws {
        context.slot.value = .bool(value)
    }

    func encode(_ value: String) throws {
        context.slot.value = .string(value)
    }

    func encode(_ value: UInt64) throws {
        context.slot.value = .integer(try signed(value))
    }

    func encode(_ value: Int64) throws {
        context.slot.value = .integer(value)
    }

    func encode(_ value: Double) throws {
        context.slot.value = .float(value)
    }

    func encode(_ value: Float) throws {
        context.slot.value = .float(Double(value))
    }

    func encode(_ value: Int) throws {
        context.slot.value = .integer(Int64(value))
    }

    // Every fixed-width integer needs its own overload: without one, the
    // generic `encode<T>` above witnesses the requirement, and the
    // integer's own `encode(to:)` calls back into it forever.
    func encode(_ value: Int8) throws { context.slot.value = .integer(Int64(value)) }
    func encode(_ value: Int16) throws { context.slot.value = .integer(Int64(value)) }
    func encode(_ value: Int32) throws { context.slot.value = .integer(Int64(value)) }
    func encode(_ value: UInt8) throws { context.slot.value = .integer(Int64(value)) }
    func encode(_ value: UInt16) throws { context.slot.value = .integer(Int64(value)) }
    func encode(_ value: UInt32) throws { context.slot.value = .integer(Int64(value)) }

    func encode(_ value: UInt) throws {
        context.slot.value = .integer(try signed(value))
    }

    /// TOML integers are signed 64-bit; larger unsigned values throw.
    private func signed<T: BinaryInteger>(_ value: T) throws -> Int64 {
        guard let i = Int64(exactly: value) else {
            throw TOMLError(message: "integer \(value) does not fit in a 64-bit signed TOML integer")
        }
        return i
    }

    func encode(_ value: Date) throws {
        context.slot.value = try context.encoder.dateEncodingStrategy.encode(value)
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
