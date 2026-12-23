import Foundation

/// Lexes a TOML 1.0 document into tokens.
///
/// The lexer validates the source encoding and control characters, skips
/// whitespace and comments, and emits tokens with 1-based line and column
/// positions. It is deliberately context-free: a run of bare-key/number
/// characters is emitted as a single `atom` token, and the parser decides
/// whether it is a key, a number, a boolean or a date/time.
public struct Lexer: Sendable {
    private let scalars: [Unicode.Scalar]
    private var index = 0
    private var line = 1
    private var column = 1

    public init(_ data: Data) throws {
        // A byte order mark is only allowed at the very start, and at most
        // one. Strip it here rather than relying on Foundation: whether
        // `String(data:encoding:)` strips a leading BOM differs between
        // Foundation versions (Swift 5.10 on Linux keeps it).
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        var body = data
        if body.starts(with: bom) { body = body.dropFirst(3) }
        // TOML input must be valid UTF-8.
        guard let text = String(data: body, encoding: .utf8) else {
            throw TOMLError(message: "input is not valid UTF-8")
        }
        var scalars = Array(text.unicodeScalars)
        // Any BOM left at the start means there were two or more.
        if body.starts(with: bom) || scalars.first == Unicode.Scalar(0xFEFF) {
            throw TOMLError(
                message: "multiple byte order marks at start of input",
                line: 1,
                column: 1
            )
        }
        for (i, scalar) in scalars.enumerated() {
            let v = scalar.value
            if v == 0x09 || v == 0x0A || v == 0x0D { continue }
            if v < 0x20 || v == 0x7F {
                throw TOMLError(
                    message: "invalid control character U+\(String(format: "%04X", v))",
                    line: Self.lineColumn(of: i, in: scalars).line,
                    column: Self.lineColumn(of: i, in: scalars).column
                )
            }
        }
        self.scalars = scalars
    }

    /// Returns the position (1-based line and column) of scalar `i`.
    static func lineColumn(of i: Int, in scalars: [Unicode.Scalar]) -> (line: Int, column: Int) {
        var line = 1
        var column = 1
        for j in 0..<i {
            if scalars[j] == "\n" {
                line += 1
                column = 1
            } else {
                column += 1
            }
        }
        return (line, column)
    }

    private mutating func advance() {
        guard index < scalars.count else { return }
        if scalars[index] == "\n" {
            line += 1
            column = 1
        } else {
            column += 1
        }
        index += 1
    }

    private var current: Unicode.Scalar? {
        index < scalars.count ? scalars[index] : nil
    }

    private var next: Unicode.Scalar? {
        index + 1 < scalars.count ? scalars[index + 1] : nil
    }

    /// The scalar `offset` ahead, or nil if out of range.
    private func scalarsSafe(_ offset: Int) -> Unicode.Scalar? {
        let i = index + offset
        return i < scalars.count ? scalars[i] : nil
    }

    /// Lexes the whole document, returning all tokens including a final eof.
    public mutating func tokenize() throws -> [Token] {
        var tokens: [Token] = []
        while true {
            try skipWhitespaceAndComments()
            guard let c = current else {
                tokens.append(Token(kind: .eof, line: line, column: column))
                return tokens
            }
            let startLine = line
            let startColumn = column
            switch c {
            case ".":
                advance()
                tokens.append(Token(kind: .dot, line: startLine, column: startColumn))
            case "=":
                advance()
                tokens.append(Token(kind: .equals, line: startLine, column: startColumn))
            case "[":
                advance()
                tokens.append(Token(kind: .leftBracket, line: startLine, column: startColumn))
            case "]":
                advance()
                tokens.append(Token(kind: .rightBracket, line: startLine, column: startColumn))
            case "{":
                advance()
                tokens.append(Token(kind: .leftBrace, line: startLine, column: startColumn))
            case "}":
                advance()
                tokens.append(Token(kind: .rightBrace, line: startLine, column: startColumn))
            case ",":
                advance()
                tokens.append(Token(kind: .comma, line: startLine, column: startColumn))
            case "\"":
                if next == "\"" && scalarsSafe(2) == "\"" {
                    let s = try lexMultiLineBasicString()
                    tokens.append(Token(kind: .multiLineBasicString(s), line: startLine, column: startColumn, endLine: line))
                } else {
                    let s = try lexBasicString()
                    tokens.append(Token(kind: .basicString(s), line: startLine, column: startColumn))
                }
            case "'":
                if next == "'" && scalarsSafe(2) == "'" {
                    let s = try lexMultiLineLiteralString()
                    tokens.append(Token(kind: .multiLineLiteralString(s), line: startLine, column: startColumn, endLine: line))
                } else {
                    let s = try lexLiteralString()
                    tokens.append(Token(kind: .literalString(s), line: startLine, column: startColumn))
                }
            case "+", "-":
                // A sign followed by a digit is a signed number; otherwise
                // the sign starts a bare key (e.g. -key, ---, -) or a signed
                // inf/nan (e.g. +inf, -nan).
                if let n = next, isDigit(n) {
                    let s = try lexSignedAtom()
                    tokens.append(Token(kind: .atom(s), line: startLine, column: startColumn))
                } else {
                    var s = String(current!)
                    advance()
                    while let d = current, isBareKeyChar(d) {
                        s.append(Character(d))
                        advance()
                    }
                    tokens.append(Token(kind: .atom(s), line: startLine, column: startColumn))
                }
            default:
                if isBareKeyStart(c) || isDigit(c) {
                    let s = try lexAtom()
                    tokens.append(Token(kind: .atom(s), line: startLine, column: startColumn))
                } else {
                    throw TOMLError(
                        message: "unexpected character \"\(String(c))\"",
                        line: startLine,
                        column: startColumn
                    )
                }
            }
        }
    }

    private func isBareKeyStart(_ c: Unicode.Scalar) -> Bool {
        c >= "a" && c <= "z" || c >= "A" && c <= "Z" || c == "_"
    }

    private func isBareKeyChar(_ c: Unicode.Scalar) -> Bool {
        isBareKeyStart(c) || isDigit(c) || c == "-"
    }

    private func isDigit(_ c: Unicode.Scalar) -> Bool {
        c >= "0" && c <= "9"
    }

    /// Characters that may continue a number/date/time atom.
    private func isAtomChar(_ c: Unicode.Scalar) -> Bool {
        isBareKeyChar(c) || isDigit(c) || c == ":"
    }

    private func isDigitScalar(_ c: Character) -> Bool {
        c.unicodeScalars.first.map(isDigit) ?? false
    }

    private mutating func skipWhitespaceAndComments() throws {
        while let c = current {
            if c == " " || c == "\t" {
                advance()
            } else if c == "\r" {
                // A carriage return must be part of a CRLF pair.
                guard next == "\n" else {
                    throw TOMLError(
                        message: "invalid carriage return not followed by newline",
                        line: line,
                        column: column
                    )
                }
                advance()
                advance()
            } else if c == "\n" {
                advance()
            } else if c == "#" {
                while let d = current, d != "\n" {
                    if d == "\r" && next != "\n" {
                        throw TOMLError(
                            message: "invalid carriage return not followed by newline",
                            line: line,
                            column: column
                        )
                    }
                    advance()
                }
            } else {
                break
            }
        }
    }

    private mutating func lexBasicString() throws -> String {
        advance() // opening quote
        var result = ""
        while true {
            guard let c = current else {
                throw TOMLError(message: "unterminated basic string", line: line, column: column)
            }
            if c == "\"" {
                advance()
                return result
            }
            if c == "\\" {
                result += try lexEscapeSequence()
            } else if c == "\n" {
                throw TOMLError(
                    message: "newline in basic string",
                    line: line,
                    column: column
                )
            } else if c == "\r" && next != "\n" {
                throw TOMLError(
                    message: "invalid carriage return not followed by newline",
                    line: line,
                    column: column
                )
            } else {
                result.unicodeScalars.append(c)
                advance()
            }
        }
    }

    private mutating func lexEscapeSequence() throws -> String {
        advance() // backslash
        guard let c = current else {
            throw TOMLError(message: "unterminated escape sequence", line: line, column: column)
        }
        switch c {
        case "b": advance(); return "\u{08}"
        case "t": advance(); return "\t"
        case "n": advance(); return "\n"
        case "f": advance(); return "\u{0C}"
        case "r": advance(); return "\r"
        case "\"": advance(); return "\""
        case "\\": advance(); return "\\"
        case "u":
            return try lexUnicodeEscape(digits: 4)
        case "U":
            return try lexUnicodeEscape(digits: 8)
        default:
            throw TOMLError(
                message: "unknown escape character \"\\\(String(c))\"",
                line: line,
                column: column
            )
        }
    }

    private mutating func lexUnicodeEscape(digits: Int) throws -> String {
        advance() // u or U
        var hex = ""
        for _ in 0..<digits {
            guard let c = current, isHexDigit(c) else {
                throw TOMLError(
                    message: "invalid unicode escape",
                    line: line,
                    column: column
                )
            }
            hex.append(Character(c))
            advance()
        }
        guard let value = UInt32(hex, radix: 16),
              let scalar = Unicode.Scalar(value) else {
            throw TOMLError(
                message: "invalid unicode escape value",
                line: line,
                column: column
            )
        }
        return String(scalar)
    }

    private func isHexDigit(_ c: Unicode.Scalar) -> Bool {
        isDigit(c) || (c >= "a" && c <= "f") || (c >= "A" && c <= "F")
    }

    private mutating func lexLiteralString() throws -> String {
        advance() // opening quote
        var result = ""
        while true {
            guard let c = current else {
                throw TOMLError(message: "unterminated literal string", line: line, column: column)
            }
            if c == "'" {
                advance()
                return result
            }
            if c == "\n" {
                throw TOMLError(
                    message: "newline in literal string",
                    line: line,
                    column: column
                )
            } else if c == "\r" && next != "\n" {
                throw TOMLError(
                    message: "invalid carriage return not followed by newline",
                    line: line,
                    column: column
                )
            }
            result.unicodeScalars.append(c)
            advance()
        }
    }

    /// Lexes a multi-line basic string (`""" ... """`).
    ///
    /// A newline immediately after the opening delimiter is trimmed. Escapes
    /// are processed as in basic strings.
    private mutating func lexMultiLineBasicString() throws -> String {
        advance() // first quote
        advance() // second quote
        advance() // third quote
        // Trim a single newline immediately after the opening delimiter.
        if current == "\n" {
            advance()
        } else if current == "\r" && next == "\n" {
            advance()
            advance()
        }
        var result = ""
        while true {
            guard let c = current else {
                throw TOMLError(
                    message: "unterminated multi-line basic string",
                    line: line,
                    column: column
                )
            }
            // Closing delimiter: a run of three to five quotes. The last
            // three are the delimiter; any earlier quotes in the run are
            // content. A run of six or more quotes is not a valid delimiter.
            if c == "\"" {
                var run = 0
                while scalarsSafe(run) == "\"" {
                    run += 1
                }
                if run >= 3 && run <= 5 {
                    for _ in 0..<(run - 3) {
                        result.unicodeScalars.append("\"")
                    }
                    for _ in 0..<run {
                        advance()
                    }
                    return result
                }
                if run >= 6 {
                    throw TOMLError(
                        message: "invalid multi-line basic string: run of \(run) quotes",
                        line: line, column: column
                    )
                }
            }
            if c == "\\" {
                // Line-ending backslash: trim the following whitespace and
                // newlines.
                if isLineEndingBackslash() {
                    try consumeLineEndingBackslash()
                } else {
                    result += try lexEscapeSequence()
                }
            } else {
                try checkCarriageReturn()
                result.unicodeScalars.append(c)
                advance()
            }
        }
    }

    /// Throws when the current scalar is a carriage return that is not part
    /// of a CRLF pair, which TOML allows nowhere.
    private func checkCarriageReturn() throws {
        if current == "\r" && next != "\n" {
            throw TOMLError(
                message: "invalid carriage return not followed by newline",
                line: line,
                column: column
            )
        }
    }

    /// True when the backslash at `index` is a line-ending backslash: it is
    /// followed (ignoring spaces and tabs) by a newline or end of input.
    private func isLineEndingBackslash() -> Bool {
        var i = index + 1
        while i < scalars.count {
            let s = scalars[i]
            if s == " " || s == "\t" {
                i += 1
            } else if s == "\n" || (s == "\r" && i + 1 < scalars.count && scalars[i + 1] == "\n") {
                return true
            } else {
                return false
            }
        }
        return true // backslash at end of input
    }

    /// Consumes a line-ending backslash and the whitespace/newlines it trims.
    private mutating func consumeLineEndingBackslash() throws {
        advance() // the backslash
        while let c = current {
            if c == " " || c == "\t" {
                advance()
            } else if c == "\n" {
                advance()
            } else if c == "\r" {
                guard next == "\n" else {
                    throw TOMLError(
                        message: "invalid carriage return not followed by newline",
                        line: line,
                        column: column
                    )
                }
                advance()
                advance()
            } else {
                break
            }
        }
    }

    /// Lexes a multi-line literal string (`''' ... '''`).
    ///
    /// A newline immediately after the opening delimiter is trimmed. No
    /// escapes are processed.
    private mutating func lexMultiLineLiteralString() throws -> String {
        advance() // first quote
        advance() // second quote
        advance() // third quote
        // Trim a single newline immediately after the opening delimiter.
        if current == "\n" {
            advance()
        } else if current == "\r" && next == "\n" {
            advance()
            advance()
        }
        var result = ""
        while true {
            guard let c = current else {
                throw TOMLError(
                    message: "unterminated multi-line literal string",
                    line: line,
                    column: column
                )
            }
            // Closing delimiter: a run of three to five quotes. The last
            // three are the delimiter; any earlier quotes in the run are
            // content. A run of six or more quotes is not a valid delimiter.
            if c == "'" {
                var run = 0
                while scalarsSafe(run) == "'" {
                    run += 1
                }
                if run >= 3 && run <= 5 {
                    for _ in 0..<(run - 3) {
                        result.unicodeScalars.append("'")
                    }
                    for _ in 0..<run {
                        advance()
                    }
                    return result
                }
                if run >= 6 {
                    throw TOMLError(
                        message: "invalid multi-line literal string: run of \(run) quotes",
                        line: line, column: column
                    )
                }
            }
            try checkCarriageReturn()
            result.unicodeScalars.append(c)
            advance()
        }
    }

    private mutating func lexSignedAtom() throws -> String {
        let sign = current!
        advance()
        // Signed inf/nan.
        if let c = current, isBareKeyStart(c) {
            var s = String(sign)
            while let d = current, isBareKeyChar(d) {
                s.append(Character(d))
                advance()
            }
            return s
        }
        guard let c = current, isDigit(c) else {
            throw TOMLError(
                message: "expected a number after sign",
                line: line,
                column: column
            )
        }
        var s = String(sign)
        while let d = current {
            if d == "." {
                if isDecimalPoint(in: s) {
                    s.append(".")
                    advance()
                } else {
                    break
                }
            } else if (d == "+" || d == "-") && isExponentSignContext(s) {
                // The exponent's own sign, as in -1e+5.
                s.append(Character(d))
                advance()
            } else if isAtomChar(d) {
                s.append(Character(d))
                advance()
            } else {
                break
            }
        }
        return s
    }

    /// Lexes an atom starting with a letter or digit: a bare key, number,
    /// boolean, or date/time.
    private mutating func lexAtom() throws -> String {
        var s = ""
        while let c = current {
            if c == "." {
                if isDecimalPoint(in: s) {
                    s.append(".")
                    advance()
                } else {
                    break
                }
            } else if (c == "+" || c == "-") && isExponentSignContext(s) {
                // A sign immediately after an e/E exponent marker belongs to
                // the number (e.g. 3e+2), not a new token.
                s.append(Character(c))
                advance()
            } else if isAtomChar(c) {
                s.append(Character(c))
                advance()
            } else {
                break
            }
        }
        // A bare date followed by a space and a time is a single date-time
        // value (the space is the date/time separator, not a token gap).
        if isBareDate(s), current == " ", let d = scalarsSafe(1), isDigit(d) {
            s.append(" ")
            advance() // consume the space
            while let t = current {
                if t == "." {
                    if isDecimalPoint(in: s) {
                        s.append(".")
                        advance()
                    } else {
                        break
                    }
                } else if isAtomChar(t) {
                    s.append(Character(t))
                    advance()
                } else {
                    break
                }
            }
        }
        // A date-time may be followed by an offset (+HH:MM or -HH:MM).
        if hasDatePart(s), let o = current, (o == "+" || o == "-"),
            let od = scalarsSafe(1), isDigit(od)
        {
            s.append(Character(o))
            advance()
            while let t = current, isAtomChar(t) {
                s.append(Character(t))
                advance()
            }
        }
        return s
    }

    /// True if `s` is exactly a bare date (YYYY-MM-DD).
    private func isBareDate(_ s: String) -> Bool {
        let scal = Array(s.unicodeScalars)
        guard scal.count == 10 else { return false }
        guard scal[4] == "-", scal[7] == "-" else { return false }
        for i in [0, 1, 2, 3, 5, 6, 8, 9] where !isDigit(scal[i]) { return false }
        return true
    }

    /// True if `s` starts with a date part (YYYY-MM-DD), i.e. it is a
    /// date-time (as opposed to a bare time).
    private func hasDatePart(_ s: String) -> Bool {
        let scal = Array(s.unicodeScalars)
        guard scal.count >= 10 else { return false }
        guard scal[4] == "-", scal[7] == "-" else { return false }
        for i in [0, 1, 2, 3, 5, 6, 8, 9] where !isDigit(scal[i]) { return false }
        return true
    }

    /// A dot is a decimal point (part of the atom) only when the atom already
    /// ends in a digit and the next character is a digit. Otherwise it is a
    /// dotted-key separator and the atom ends before it.
    private func isDecimalPoint(in s: String) -> Bool {
        guard let prev = s.last, isDigitScalar(prev) else { return false }
        guard index + 1 < scalars.count else { return false }
        return isDigit(scalars[index + 1])
    }

    /// True when the atom ends in an `e`/`E` exponent marker preceded by a
    /// digit, so a following `+`/`-` is the exponent sign (e.g. `3e+2`).
    private func isExponentSignContext(_ s: String) -> Bool {
        // Look at the end only: this runs for every hyphen of an atom, so
        // reading the whole atom would take quadratic time on a long key.
        var tail = s.unicodeScalars.reversed().makeIterator()
        guard let last = tail.next(), last == "e" || last == "E" else { return false }
        guard let digit = tail.next() else { return false }
        return isDigit(digit)
    }
}
