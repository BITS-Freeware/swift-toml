import Foundation

/// A value in a parsed TOML 1.0 document.
///
/// Datetime and date/time cases carry the canonical string form:
/// - `dateTime`: offset date-time, RFC 3339 (e.g. `1979-05-27T07:32:00Z`).
/// - `localDateTime`: RFC 3339 without the offset (e.g. `1979-05-27T07:32:00`).
/// - `localDate`: the date part (e.g. `1979-05-27`).
/// - `localTime`: the time part (e.g. `07:32:00`).
public enum TOMLValue: Equatable, Sendable {
    case string(String)
    case integer(Int64)
    case float(Double)
    case bool(Bool)
    case dateTime(String)
    case localDateTime(String)
    case localDate(String)
    case localTime(String)
    case array([TOMLValue])
    case table([String: TOMLValue])
}

/// An error while parsing or encoding TOML.
public struct TOMLError: Error, Equatable, Sendable {
    public let message: String
    /// 1-based line and column of the error, when known.
    public let line: Int?
    public let column: Int?

    public init(message: String, line: Int? = nil, column: Int? = nil) {
        self.message = message
        self.line = line
        self.column = column
    }
}

public enum TOML {
    /// Parses a TOML 1.0 document.
    public static func parse(_ data: Data) throws -> TOMLValue {
        throw TOMLError(message: "TOML.parse is not implemented yet")
    }

    /// Serializes a value to TOML 1.0 text.
    public static func encode(_ value: TOMLValue) throws -> Data {
        throw TOMLError(message: "TOML.encode is not implemented yet")
    }

    /// Encodes a value as the tagged JSON used by the toml-test harness.
    public static func taggedJSON(_ value: TOMLValue) throws -> String {
        throw TOMLError(message: "TOML.taggedJSON is not implemented yet")
    }

    /// Decodes a value from the tagged JSON used by the toml-test harness.
    public static func value(fromTaggedJSON data: Data) throws -> TOMLValue {
        throw TOMLError(message: "TOML.value(fromTaggedJSON:) is not implemented yet")
    }
}
