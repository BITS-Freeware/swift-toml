import Foundation

/// A single lexical token with its 1-based line and column (in Unicode
/// scalars) in the source.
public struct Token: Equatable, Sendable {
    public let kind: TokenKind
    public let line: Int
    public let column: Int
    /// The 1-based line the token ends on (the line after its last source
    /// character). For a single-line token this equals `line`; a multi-line
    /// string token ends on a later line.
    public let endLine: Int

    public init(kind: TokenKind, line: Int, column: Int, endLine: Int? = nil) {
        self.kind = kind
        self.line = line
        self.column = column
        self.endLine = endLine ?? line
    }
}

/// The kinds of tokens a TOML 1.0 source can contain.
///
/// String tokens carry the decoded string value. `atom` carries the raw
/// source text of a bare key, number, boolean or date/time; the parser
/// classifies it from its position in the document.
public enum TokenKind: Equatable, Sendable {
    case dot
    case equals
    case leftBracket
    case rightBracket
    case leftBrace
    case rightBrace
    case comma
    case atom(String)
    case basicString(String)
    case literalString(String)
    case multiLineBasicString(String)
    case multiLineLiteralString(String)
    case eof
}
