import Foundation

/// A recursive-descent parser over the token stream produced by `Lexer`.
///
/// M2 parses a document of top-level `key = value` pairs where the value is a
/// scalar (string, integer, float, boolean, or date/time). Arrays, tables and
/// dotted keys arrive in later milestones.
struct Parser {
    private let tokens: [Token]
    private var index = 0

    init(tokens: [Token]) {
        self.tokens = tokens
    }

    /// Parses a whole document into a top-level table.
    mutating func parseDocument() throws -> TOMLValue {
        var table: [String: TOMLValue] = [:]
        while current.kind != .eof {
            let key = try parseKey()
            try expect(.equals)
            let value = try parseValue()
            if table[key] != nil {
                throw error("duplicate key \"\(key)\"", at: current)
            }
            table[key] = value
        }
        return .table(table)
    }

    // MARK: - Keys

    /// Parses a key. M2 supports a single bare key (an atom).
    private mutating func parseKey() throws -> String {
        guard case let .atom(text) = current.kind else {
            throw error("expected a key", at: current)
        }
        advance()
        return text
    }

    // MARK: - Values

    /// Parses a scalar value.
    private mutating func parseValue() throws -> TOMLValue {
        switch current.kind {
        case .basicString(let s):
            advance(); return .string(s)
        case .literalString(let s):
            advance(); return .string(s)
        case .multiLineBasicString(let s):
            advance(); return .string(s)
        case .multiLineLiteralString(let s):
            advance(); return .string(s)
        case .atom(let text):
            let value = try ValueParser.value(from: text)
            advance()
            return value
        default:
            throw error("expected a value", at: current)
        }
    }

    // MARK: - Token helpers

    private var current: Token { tokens[index] }

    private mutating func advance() {
        if index < tokens.count - 1 { index += 1 }
    }

    private mutating func expect(_ kind: TokenKind) throws {
        guard current.kind == kind else {
            throw error("expected \(kind), got \(current.kind)", at: current)
        }
        advance()
    }

    private func error(_ message: String, at token: Token) -> TOMLError {
        TOMLError(message: message, line: token.line, column: token.column)
    }
}
