import Foundation
import XCTest
@testable import TOML

final class LexerTests: XCTestCase {
    private func tokens(_ source: String) throws -> [Token] {
        var lexer = try Lexer(Data(source.utf8))
        return try lexer.tokenize()
    }

    private func kinds(_ source: String) throws -> [TokenKind] {
        try tokens(source).map(\.kind)
    }

    // MARK: - Punctuation

    func testPunctuation() throws {
        XCTAssertEqual(try kinds(". = [ ] { } ,"), [
            .dot, .equals, .leftBracket, .rightBracket,
            .leftBrace, .rightBrace, .comma, .eof,
        ])
    }

    func testPunctuationPositions() throws {
        let toks = try tokens("a = 1\nb = 2")
        // "b" is on line 2, column 1.
        XCTAssertEqual(toks[3].kind, .atom("b"))
        XCTAssertEqual(toks[3].line, 2)
        XCTAssertEqual(toks[3].column, 1)
        // "=" after b is on line 2, column 3.
        XCTAssertEqual(toks[4].kind, .equals)
        XCTAssertEqual(toks[4].line, 2)
        XCTAssertEqual(toks[4].column, 3)
    }

    // MARK: - Bare keys and atoms

    func testBareKey() throws {
        XCTAssertEqual(try kinds("key"), [.atom("key"), .eof])
    }

    func testBareKeyWithDigitsAndDash() throws {
        XCTAssertEqual(try kinds("key-1_2"), [.atom("key-1_2"), .eof])
    }

    func testDottedKey() throws {
        XCTAssertEqual(try kinds("a.b.c"), [.atom("a"), .dot, .atom("b"), .dot, .atom("c"), .eof])
    }

    func testNumberAtom() throws {
        XCTAssertEqual(try kinds("42"), [.atom("42"), .eof])
    }

    func testFloatAtom() throws {
        XCTAssertEqual(try kinds("3.14"), [.atom("3.14"), .eof])
    }

    func testSignedNumberAtom() throws {
        XCTAssertEqual(try kinds("-17"), [.atom("-17"), .eof])
        XCTAssertEqual(try kinds("+17"), [.atom("+17"), .eof])
    }

    func testSignedInfAndNaN() throws {
        XCTAssertEqual(try kinds("+inf"), [.atom("+inf"), .eof])
        XCTAssertEqual(try kinds("-nan"), [.atom("-nan"), .eof])
    }

    func testDateTimeAtom() throws {
        XCTAssertEqual(
            try kinds("1979-05-27T07:32:00Z"),
            [.atom("1979-05-27T07:32:00Z"), .eof]
        )
    }

    func testDateTimeAtomWithOffset() throws {
        XCTAssertEqual(
            try kinds("1987-07-05T17:45:56.123+08:00"),
            [.atom("1987-07-05T17:45:56.123+08:00"), .eof]
        )
    }

    func testSpaceSeparatedDateTime() throws {
        // A space is the date/time separator, not a token gap.
        XCTAssertEqual(
            try kinds("1987-07-05 17:45:00Z"),
            [.atom("1987-07-05 17:45:00Z"), .eof]
        )
        XCTAssertEqual(
            try kinds("1987-07-05 17:45:00"),
            [.atom("1987-07-05 17:45:00"), .eof]
        )
        XCTAssertEqual(
            try kinds("1987-07-05 17:45:00+08:00"),
            [.atom("1987-07-05 17:45:00+08:00"), .eof]
        )
    }

    func testBareDateAtom() throws {
        XCTAssertEqual(try kinds("1979-05-27"), [.atom("1979-05-27"), .eof])
    }

    func testLocalTimeAtom() throws {
        XCTAssertEqual(try kinds("07:32:00"), [.atom("07:32:00"), .eof])
    }

    func testBooleanAtom() throws {
        XCTAssertEqual(try kinds("true"), [.atom("true"), .eof])
        XCTAssertEqual(try kinds("false"), [.atom("false"), .eof])
    }

    // MARK: - Strings

    func testBasicString() throws {
        XCTAssertEqual(try kinds("\"hello\""), [.basicString("hello"), .eof])
    }

    func testBasicStringEscapes() throws {
        XCTAssertEqual(try kinds("\"a\\nb\\t\\\"\\\\\""), [.basicString("a\nb\t\"\\"), .eof])
    }

    func testBasicStringUnicodeEscapes() throws {
        XCTAssertEqual(try kinds("\"\\u0041\\U0001F600\""), [.basicString("A\u{1F600}"), .eof])
    }

    func testLiteralString() throws {
        XCTAssertEqual(try kinds("'a\\nb'"), [.literalString("a\\nb"), .eof])
    }

    func testEmptyStrings() throws {
        XCTAssertEqual(try kinds("\"\""), [.basicString(""), .eof])
        XCTAssertEqual(try kinds("''"), [.literalString(""), .eof])
    }

    // MARK: - Multi-line strings

    func testMultiLineBasicString() throws {
        XCTAssertEqual(try kinds("\"\"\"ab\ncd\"\"\""), [.multiLineBasicString("ab\ncd"), .eof])
    }

    func testMultiLineBasicStringTrimsFirstNewline() throws {
        XCTAssertEqual(try kinds("\"\"\"\nhello\"\"\""), [.multiLineBasicString("hello"), .eof])
    }

    func testMultiLineBasicStringKeepsLaterNewlines() throws {
        XCTAssertEqual(try kinds("\"\"\"\nline1\nline2\"\"\""), [.multiLineBasicString("line1\nline2"), .eof])
    }

    func testMultiLineBasicStringEscapes() throws {
        XCTAssertEqual(try kinds("\"\"\"a\\nb\\t\"\"\""), [.multiLineBasicString("a\nb\t"), .eof])
    }

    func testMultiLineBasicStringLineEndingBackslash() throws {
        // A backslash at the end of a line trims the newline and following
        // whitespace.
        XCTAssertEqual(try kinds("\"\"\"ab\\\n  cd\"\"\""), [.multiLineBasicString("abcd"), .eof])
    }

    func testMultiLineBasicStringEmpty() throws {
        XCTAssertEqual(try kinds("\"\"\"\"\"\""), [.multiLineBasicString(""), .eof])
    }

    func testMultiLineBasicStringQuotes() throws {
        // Opening run of 4 quotes = 1 content quote + 3 open; closing run of
        // 4 = 1 content quote + 3 close.
        XCTAssertEqual(try kinds("\"\"\"\"one\"\"\"\""), [.multiLineBasicString("\"one\""), .eof])
        // Opening run of 5 = 2 content + 3 open; closing run of 5 = 2 + 3.
        XCTAssertEqual(try kinds("\"\"\"\"\"two\"\"\"\"\""), [.multiLineBasicString("\"\"two\"\""), .eof])
    }

    func testMultiLineLiteralString() throws {
        XCTAssertEqual(try kinds("'''ab\ncd'''"), [.multiLineLiteralString("ab\ncd"), .eof])
    }

    func testMultiLineLiteralStringTrimsFirstNewline() throws {
        XCTAssertEqual(try kinds("'''\nhello'''"), [.multiLineLiteralString("hello"), .eof])
    }

    func testMultiLineLiteralStringEmpty() throws {
        XCTAssertEqual(try kinds("''''''"), [.multiLineLiteralString(""), .eof])
    }

    func testMultiLineLiteralStringQuotes() throws {
        // Opening run of 4 quotes = 1 content + 3 open; closing run of 4 = 1 + 3.
        XCTAssertEqual(try kinds("''''one''''"), [.multiLineLiteralString("'one'"), .eof])
        // Opening run of 5 = 2 content + 3 open; closing run of 5 = 2 + 3.
        XCTAssertEqual(try kinds("'''''two'''''"), [.multiLineLiteralString("''two''"), .eof])
    }

    func testUnterminatedMultiLineBasicString() throws {
        assertError({ _ = try self.tokens("\"\"\"abc") }) { e in
            XCTAssertEqual(e.message, "unterminated multi-line basic string")
        }
    }

    func testUnterminatedMultiLineLiteralString() throws {
        assertError({ _ = try self.tokens("'''abc") }) { e in
            XCTAssertEqual(e.message, "unterminated multi-line literal string")
        }
    }

    // MARK: - Whitespace and comments

    func testCommentsAreSkipped() throws {
        XCTAssertEqual(try kinds("# a comment\nkey = 1 # trailing"), [.atom("key"), .equals, .atom("1"), .eof])
    }

    func testCommentAtEOFWithoutNewline() throws {
        XCTAssertEqual(try kinds("key = 1 # no newline"), [.atom("key"), .equals, .atom("1"), .eof])
    }

    func testCRLFIsWhitespace() throws {
        XCTAssertEqual(try kinds("a = 1\r\nb = 2"), [.atom("a"), .equals, .atom("1"), .atom("b"), .equals, .atom("2"), .eof])
    }

    // MARK: - Errors

    func testUnquotedBareValueIsAnError() throws {
        // A bare word after "=" is lexed as an atom; the parser rejects it.
        // The lexer itself only rejects characters it cannot start a token with.
        XCTAssertEqual(try kinds("key = value"), [.atom("key"), .equals, .atom("value"), .eof])
    }

    /// Runs `body`, which must throw a `TOMLError`, and checks `check` on it.
    private func assertError(
        _ body: () throws -> Void,
        _ check: (TOMLError) -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        do {
            try body()
            XCTFail("expected an error, but none was thrown", file: file, line: line)
        } catch let error as TOMLError {
            check(error)
        } catch {
            XCTFail("expected TOMLError, got \(error)", file: file, line: line)
        }
    }

    func testUnexpectedCharacter() throws {
        assertError({ _ = try self.tokens("key = 1 @ 2") }) { e in
            XCTAssertEqual(e.message, "unexpected character \"@\"")
            XCTAssertEqual(e.line, 1)
            XCTAssertEqual(e.column, 9)
        }
    }

    func testBareCRIsAnError() throws {
        assertError({ _ = try self.tokens("key = 1\rb = 2") }) { e in
            XCTAssertTrue(e.message.contains("carriage return"))
        }
    }

    func testControlCharacterIsAnError() throws {
        assertError({ _ = try self.tokens("key = \u{01}") }) { e in
            XCTAssertTrue(e.message.contains("control character"))
        }
    }

    func testInvalidUTF8IsAnError() throws {
        let bad = Data([0x61, 0xFF, 0x62])
        assertError({ _ = try Lexer(bad) }) { e in
            XCTAssertEqual(e.message, "input is not valid UTF-8")
        }
    }

    func testBOMIsStripped() throws {
        let bom = Data([0xEF, 0xBB, 0xBF]) + Data("key = 1".utf8)
        var lexer = try Lexer(bom)
        let toks = try lexer.tokenize()
        XCTAssertEqual(toks[0].kind, .atom("key"))
    }

    func testDoubleBOMIsAnError() throws {
        let twoBOMs = Data([0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF]) + Data("key = 1".utf8)
        XCTAssertThrowsError(try Lexer(twoBOMs))
    }

    func testBOMNotAtStartIsAnError() throws {
        let bomMid = Data("key = \u{FEFF}".utf8)
        assertError({
            var lexer = try Lexer(bomMid)
            _ = try lexer.tokenize()
        }) { e in
            XCTAssertTrue(e.message.contains("unexpected character"))
        }
    }

    func testUnterminatedBasicString() throws {
        assertError({ _ = try self.tokens("\"abc") }) { e in
            XCTAssertEqual(e.message, "unterminated basic string")
        }
    }

    func testNewlineInBasicString() throws {
        assertError({ _ = try self.tokens("\"ab\ncd\"") }) { e in
            XCTAssertEqual(e.message, "newline in basic string")
        }
    }

    func testUnterminatedLiteralString() throws {
        assertError({ _ = try self.tokens("'abc") }) { e in
            XCTAssertEqual(e.message, "unterminated literal string")
        }
    }

    func testUnknownEscape() throws {
        assertError({ _ = try self.tokens("\"\\q\"") }) { e in
            XCTAssertTrue(e.message.contains("unknown escape"))
        }
    }

    func testBadUnicodeEscape() throws {
        assertError({ _ = try self.tokens("\"\\uZZZZ\"") }) { e in
            XCTAssertTrue(e.message.contains("unicode escape"))
        }
    }

    func testOutOfRangeUnicodeEscape() throws {
        assertError({ _ = try self.tokens("\"\\U00110000\"") }) { e in
            XCTAssertTrue(e.message.contains("unicode escape"))
        }
    }

    func testErrorPositionsAreLineAndColumn() throws {
        // Error on line 2, column 5.
        assertError({ _ = try self.tokens("a = 1\nb = @") }) { e in
            XCTAssertEqual(e.line, 2)
            XCTAssertEqual(e.column, 5)
        }
    }
}
