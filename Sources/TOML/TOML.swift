// The public API is Data-based, so re-export Foundation: `import TOML` alone
// is enough to call TOML.parse / TOML.encode and use Data.
@_exported import Foundation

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
    /// A machine-readable category for an error.
    public enum Kind: Sendable, Equatable {
        /// The input is not valid TOML, or a value cannot be represented.
        case syntax
        /// The input or value exceeds a configured limit, such as the
        /// maximum nesting depth.
        case limitExceeded
    }

    public let message: String
    /// The category of the error.
    public let kind: Kind
    /// 1-based line and column of the error, when known.
    public let line: Int?
    public let column: Int?

    public init(message: String, line: Int? = nil, column: Int? = nil, kind: Kind = .syntax) {
        self.message = message
        self.kind = kind
        self.line = line
        self.column = column
    }
}

public enum TOML {
    /// The default limit on nesting depth for parsing and encoding.
    public static let defaultMaxDepth = 256

    /// Parses a TOML 1.0 document, with nesting limited to
    /// `defaultMaxDepth`.
    public static func parse(_ data: Data) throws -> TOMLValue {
        try parse(data, maxDepth: defaultMaxDepth)
    }

    /// Parses a TOML 1.0 document.
    ///
    /// - Parameter maxDepth: the deepest nesting of arrays, inline tables
    ///   and dotted-key parts to accept. Deeper input throws a `TOMLError`
    ///   of kind `.limitExceeded` instead of exhausting the stack.
    public static func parse(_ data: Data, maxDepth: Int) throws -> TOMLValue {
        var lexer = try Lexer(data)
        let tokens = try lexer.tokenize()
        var parser = Parser(tokens: tokens, maxDepth: maxDepth)
        return try parser.parseDocument()
    }

    /// Serializes a value to TOML 1.0 text, with nesting limited to
    /// `defaultMaxDepth`.
    public static func encode(_ value: TOMLValue) throws -> Data {
        try encode(value, maxDepth: defaultMaxDepth)
    }

    /// Serializes a value to TOML 1.0 text.
    ///
    /// - Parameter maxDepth: the deepest nesting to emit; deeper values
    ///   throw a `TOMLError` of kind `.limitExceeded`.
    public static func encode(_ value: TOMLValue, maxDepth: Int) throws -> Data {
        try TOMLSerializer.encode(value, maxDepth: maxDepth)
    }

    /// Encodes a value as the tagged JSON used by the toml-test harness.
    public static func taggedJSON(_ value: TOMLValue) throws -> String {
        try TaggedJSON.encode(value)
    }

    /// Decodes a value from the tagged JSON used by the toml-test harness.
    public static func value(fromTaggedJSON data: Data) throws -> TOMLValue {
        try TaggedJSON.decode(data)
    }
}
