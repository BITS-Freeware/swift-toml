import Foundation

/// A recursive-descent parser over the token stream produced by `Lexer`.
///
/// M3 parses a complete TOML 1.0 document: key/value pairs, dotted keys,
/// standard tables, arrays of tables, inline tables and arrays, enforcing
/// every redefinition rule of the specification.
struct Parser {
    private let tokens: [Token]
    private var index = 0
    private let root = TableNode()
    /// The table that receives the next key/value pair.
    private var target: TableNode
    /// The deepest nesting of arrays, inline tables and dotted-key parts
    /// the parser accepts.
    private let maxDepth: Int
    /// Current nesting depth of the value being parsed.
    private var depth = 0
    /// Depth of the table that the current header names, counting each
    /// table and each array of tables on the path to it.
    private var headerDepth = 0

    init(tokens: [Token], maxDepth: Int = TOML.defaultMaxDepth) {
        self.tokens = tokens
        self.maxDepth = maxDepth
        self.target = root
    }

    /// Throws when `depth` exceeds the nesting limit.
    private func checkDepth(_ depth: Int, at token: Token) throws {
        if depth > maxDepth {
            throw TOMLError(
                message: "nesting depth exceeds the limit of \(maxDepth)",
                line: token.line,
                column: token.column,
                kind: .limitExceeded
            )
        }
    }

    /// Parses the value of a key whose dotted key has `parts` parts. Each
    /// extra part nests the value one table deeper.
    private mutating func parseNestedValue(base: Int, keyParts parts: Int) throws -> TOMLValue {
        let saved = depth
        depth = base + parts - 1
        defer { depth = saved }
        try checkDepth(depth, at: current)
        return try parseValue()
    }

    /// Parses a whole document into a top-level table.
    mutating func parseDocument() throws -> TOMLValue {
        // The line on which the previous top-level construct ended. A new
        // construct must start on a strictly later line: TOML never allows
        // two key/value pairs or a pair and a table header on the same line.
        var lastEndLine = 0
        while current.kind != .eof {
            if current.line <= lastEndLine {
                throw TOMLError(
                    message: "unexpected content on the same line as the previous entry",
                    line: current.line,
                    column: current.column
                )
            }
            if current.kind == .leftBracket {
                try parseTableHeader()
            } else {
                let keyLine = current.line
                let key = try parseKey()
                // The '=' must be on the same line as the key.
                if current.kind != .equals || current.line != keyLine {
                    throw error("expected '=' on the same line as the key", at: current)
                }
                try expect(.equals)
                // The value must be on the same line as the '='.
                if current.line != keyLine {
                    throw error("expected a value on the same line as the key", at: current)
                }
                let value = try parseNestedValue(base: headerDepth, keyParts: key.count)
                try root.set(key: key, value: value, in: target, at: current)
            }
            lastEndLine = tokens[index - 1].endLine
        }
        return root.value
    }

    // MARK: - Table headers

    /// Parses `[a.b]` (standard table) or `[[a.b]]` (array of tables).
    private mutating func parseTableHeader() throws {
        let headerLine = current.line
        try expect(.leftBracket)
        let firstBracket = tokens[index - 1]
        let isArrayOfTables = current.kind == .leftBracket
        if isArrayOfTables {
            // The two '[' must be adjacent — no space between them.
            if current.column != firstBracket.column + 1 {
                throw error("no space allowed between the two '[' of an array-of-tables header", at: current)
            }
            try expect(.leftBracket)
        }
        let key = try parseKey()
        // The closing bracket must be on the same line as the header start.
        if current.kind != .rightBracket || current.line != headerLine {
            throw error("expected ']' to close the table header", at: current)
        }
        try expect(.rightBracket)
        let firstClosing = tokens[index - 1]
        if isArrayOfTables {
            // The two ']' must be adjacent — no space between them.
            if current.kind != .rightBracket || current.line != headerLine
                || current.column != firstClosing.column + 1 {
                throw error("no space allowed between the two ']' of an array-of-tables header", at: current)
            }
            try expect(.rightBracket)
        } else if current.kind == .rightBracket {
            // A stray second ']' (e.g. `[[table] ]`).
            throw error("unexpected ']' after table header", at: current)
        }
        if isArrayOfTables {
            target = try root.appendTable(key: key, at: current)
        } else {
            target = try root.defineTable(key: key, at: current)
        }
        // Arrays of tables on the path nest the table deeper than its key
        // parts alone, and the encoder counts them, so the parser does too.
        headerDepth = target.depth
        try checkDepth(headerDepth, at: firstBracket)
    }

    // MARK: - Keys

    /// Parses a key: a dotted sequence of bare keys or quoted strings.
    ///
    /// The lexer merges a decimal point into a numeric atom (so `3.14` is one
    /// atom), which is correct in value position. In key position a dot is
    /// always a separator — a bare key part can never contain a dot — so an
    /// atom that contains a dot is split back into its parts here.
    private mutating func parseKey() throws -> [String] {
        // An early bound on key length: a key of n parts nests at least
        // n - 1 tables deep. Callers check the exact depth.
        var parts = try parseKeyPartTokens()
        try checkDepth(parts.count - 1, at: current)
        while current.kind == .dot {
            advance()
            parts += try parseKeyPartTokens()
            try checkDepth(parts.count - 1, at: current)
        }
        return parts
    }

    /// Parses one token of a key into its key-part strings.
    ///
    /// A bare-key atom containing a dot is split on the dots (the lexer
    /// produces one atom for `1.2` or `2002-01-02.2024-01-03`); a quoted
    /// string is a single part even if it contains dots.
    private mutating func parseKeyPartTokens() throws -> [String] {
        switch current.kind {
        case .atom(let text):
            // The lexer also lets `:`, `+` and a space into an atom, for
            // times, exponents and offsets. None of them can be in a key.
            guard text.utf8.allSatisfy(Self.isBareKeyByteOrDot) else {
                throw error("invalid character in bare key \"\(text)\"", at: current)
            }
            advance()
            if text.contains(".") {
                return text.split(separator: ".").map(String.init)
            }
            return [text]
        case .basicString(let s):
            advance()
            return [s]
        case .literalString(let s):
            advance()
            return [s]
        default:
            throw error("expected a key part", at: current)
        }
    }

    /// True for the bytes a bare key may contain, and for the dot that the
    /// lexer may have merged into an atom.
    private static func isBareKeyByteOrDot(_ c: UInt8) -> Bool {
        switch c {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "_"), UInt8(ascii: "-"), UInt8(ascii: "."):
            return true
        default:
            return false
        }
    }

    // MARK: - Values

    /// Parses a value: a scalar, an array, or an inline table.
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
            guard let value = ValueParser.parse(text) else {
                throw error("invalid value: \"\(text)\"", at: current)
            }
            advance()
            return value
        case .leftBracket:
            return try parseArray()
        case .leftBrace:
            return try parseInlineTable()
        default:
            throw error("expected a value", at: current)
        }
    }

    /// Parses an array: `[ value, value, ... ]`, possibly spanning lines,
    /// with an optional trailing comma.
    private mutating func parseArray() throws -> TOMLValue {
        try expect(.leftBracket)
        depth += 1
        defer { depth -= 1 }
        try checkDepth(depth, at: tokens[index - 1])
        var elements: [TOMLValue] = []
        if current.kind == .rightBracket {
            advance()
            return .array(elements)
        }
        while true {
            let value = try parseValue()
            elements.append(value)
            if current.kind == .comma {
                advance()
                if current.kind == .rightBracket { break }
                continue
            }
            if current.kind == .rightBracket {
                break
            }
            throw error("expected ',' or ']' in array", at: current)
        }
        try expect(.rightBracket)
        return .array(elements)
    }

    /// Parses an inline table: `{ key = value, ... }`.
    ///
    /// Inline tables are complete when the closing brace is reached; they
    /// cannot be extended later. Dotted keys are allowed and create nested
    /// tables, as in the spec example `animal = { type.name = "pug" }`.
    private mutating func parseInlineTable() throws -> TOMLValue {
        try expect(.leftBrace)
        depth += 1
        defer { depth -= 1 }
        try checkDepth(depth, at: tokens[index - 1])
        let openLine = tokens[index - 1].line
        let node = TableNode()
        node.isInline = true
        // Newlines are allowed inside an inline table only within a value.
        // The first key, or the closing brace of an empty table, must be on
        // the same line as the opening brace.
        if current.line != openLine {
            throw error("newline not allowed in inline table", at: current)
        }
        if current.kind == .rightBrace {
            advance()
            return node.value
        }
        while true {
            let keyStartLine = current.line
            let key = try parseKey()
            // '=' must be on the same line as the key.
            if current.kind != .equals || current.line != keyStartLine {
                throw error("newline not allowed in inline table", at: current)
            }
            try expect(.equals)
            let equalsLine = tokens[index - 1].line
            // The value must begin on the same line as '='.
            if current.line != equalsLine {
                throw error("newline not allowed in inline table", at: current)
            }
            let value = try parseNestedValue(base: depth, keyParts: key.count)
            try node.set(key: key, value: value, in: node, at: current)
            let valueEndLine = tokens[index - 1].endLine
            if current.kind == .comma {
                // A comma may not be the last token before '}'.
                if tokens[index + 1].kind == .rightBrace {
                    throw error("trailing comma not allowed in inline table", at: current)
                }
                if current.line != valueEndLine {
                    throw error("newline not allowed in inline table", at: current)
                }
                let commaLine = current.line
                advance()
                if current.kind == .rightBrace { break }
                // The next key must be on the same line as the comma.
                if current.line != commaLine {
                    throw error("newline not allowed in inline table", at: current)
                }
                continue
            }
            if current.kind == .rightBrace {
                if current.line != valueEndLine {
                    throw error("newline not allowed in inline table", at: current)
                }
                break
            }
            throw error("expected ',' or '}' in inline table", at: current)
        }
        try expect(.rightBrace)
        return node.value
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
