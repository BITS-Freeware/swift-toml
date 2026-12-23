import Foundation
import XCTest
@testable import TOML

/// Documents that the parser used to accept although TOML 1.0 forbids them,
/// found by comparing it with an independent parser on generated input.
final class StrictnessTests: XCTestCase {
    private func assertRejected(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try TOML.parse(Data(text.utf8)), text.debugDescription, file: file, line: line) { error in
            XCTAssertNotNil((error as? TOMLError)?.line, "no position", file: file, line: line)
        }
    }

    func testInfinitySpelledOutIsRejected() {
        assertRejected("a = infinity")
        assertRejected("a = -infinity")
    }

    func testBareCarriageReturnInMultiLineStringIsRejected() throws {
        assertRejected("a = \"\"\"x\ry\"\"\"")
        assertRejected("a = '''x\ry'''")
        XCTAssertEqual(try TOML.parse(Data("a = '''x\r\ny'''".utf8)), .table(["a": .string("x\r\ny")]))
    }

    func testBareKeysHoldOnlyBareKeyCharacters() throws {
        for key in ["a:b", "+", "+a", "1:2", "3e+2", "a.b:c"] {
            assertRejected("\(key) = 1")
            assertRejected("[\(key)]")
            assertRejected("a = { \(key) = 1 }")
        }
        assertRejected("1979-05-27 07 = 1")
        XCTAssertEqual(
            try TOML.parse(Data("-1 = 1\n3.1e2 = 2".utf8)),
            .table(["-1": .integer(1), "3": .table(["1e2": .integer(2)])])
        )
    }

    func testDottedKeyDefinesAnImpliedTable() throws {
        assertRejected("[a.b.c]\n[a]\nb.t = 1\n[a.b]")
        // Without the dotted key, the header may still define the table.
        XCTAssertNoThrow(try TOML.parse(Data("[a.b.c]\n[a]\nt = 1\n[a.b]".utf8)))
    }

    func testNewlineInEmptyInlineTableIsRejected() {
        assertRejected("a = {\n}")
    }

    func testLongHyphenatedKeyParsesQuickly() throws {
        // Quadratic time would need minutes here.
        let key = "a" + String(repeating: "-", count: 400_000)
        let start = Date()
        XCTAssertEqual(try TOML.parse(Data("\(key) = 1".utf8)), .table([key: .integer(1)]))
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }
}
