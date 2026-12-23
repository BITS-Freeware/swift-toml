import Foundation

/// A node in the parsed document tree.
///
/// The parser builds the document as a tree of `TableNode`s. A node is a
/// table: an ordered map of key to child node. A leaf node holds a scalar
/// or array value. This shape makes the TOML 1.0 redefinition rules easy
/// to state:
///
/// - a key may not be redefined as a different kind of value;
/// - a table may not be redefined as a value or another table;
/// - a table may be extended by key/value pairs in the table's own
///   section, or reopened by an explicit `[table]` header;
/// - an array of tables may be extended by repeated `[[table]]` headers;
/// - an inline table is complete when its closing brace is reached and
///   may not be extended afterwards;
/// - a dotted key may not extend an array of tables or an inline table.
final class TableNode {
    /// The children of this table, in first-seen key order.
    private(set) var children: [String: TableNode] = [:]
    /// The order in which keys were first seen.
    private(set) var order: [String] = []
    /// The value of this node, when it is a leaf.
    private(set) var leaf: TOMLValue?
    /// True when this table was created by an inline table `{ ... }`.
    var isInline = false
    /// True when this table was defined by an explicit `[table]` header.
    private(set) var isExplicit = false
    /// True when this table was created as an intermediate by a dotted key.
    /// Such a table may not later be named by an explicit `[table]` header.
    private(set) var createdByDottedKey = false
    /// True when this node is an array of tables.
    private(set) var isArrayOfTables = false
    /// The elements of this array of tables, in order.
    private(set) var elements: [TableNode] = []
    /// How deeply this node nests in the document's value tree: the root is
    /// 0, and each table or array of tables adds one level, as does each
    /// element of an array of tables.
    private(set) var depth = 0

    init() {}

    /// The value of this node: the leaf value, the array of table
    /// elements, or a table of the children.
    var value: TOMLValue {
        if let leaf { return leaf }
        if isArrayOfTables {
            return .array(elements.map { $0.value })
        }
        var table: [String: TOMLValue] = [:]
        for key in order {
            table[key] = children[key]!.value
        }
        return .table(table)
    }

    /// Sets a key/value pair in this table, following the dotted key.
    ///
    /// Intermediate parts of the key become implicit tables. The final
    /// part must not already exist as a value or a table.
    func set(key: [String], value: TOMLValue, in table: TableNode, at token: Token) throws {
        var node = table
        for (i, part) in key.enumerated() {
            let isLast = i == key.count - 1
            if isLast {
                if node.children[part] != nil {
                    throw TOMLError(
                        message: "duplicate key \"\(part)\"",
                        line: token.line, column: token.column
                    )
                }
                node.addLeaf(part, value: value)
                return
            }
            // Intermediate part: descend, creating an implicit table.
            if let existing = node.children[part] {
                if existing.leaf != nil {
                    throw TOMLError(
                        message: "key \"\(part)\" is a value and cannot be extended as a table",
                        line: token.line, column: token.column
                    )
                }
                if existing.isArrayOfTables || existing.isInline {
                    throw TOMLError(
                        message: "key \"\(part)\" cannot be extended with a dotted key",
                        line: token.line, column: token.column
                    )
                }
                // A dotted key may not descend into a table that was
                // explicitly defined by a [table] header (TOML 1.0).
                if existing.isExplicit {
                    throw TOMLError(
                        message: "dotted key \"\(part)\" cannot extend the table defined by a header",
                        line: token.line, column: token.column
                    )
                }
                // The dotted key defines this table, even when an earlier
                // header such as `[a.b.c]` had only implied it, so a later
                // header may not define it again.
                existing.createdByDottedKey = true
                node = existing
            } else {
                let child = TableNode()
                child.createdByDottedKey = true
                node.addChild(part, node: child)
                node = child
            }
        }
    }

    /// Defines an explicit table `[a.b]`.
    ///
    /// The table must not already exist as a value, an array of tables,
    /// or a table that was already defined explicitly.
    func defineTable(key: [String], at token: Token) throws -> TableNode {
        var node = self
        for (i, part) in key.enumerated() {
            let isLast = i == key.count - 1
            if isLast {
                if let existing = node.children[part] {
                    if existing.leaf != nil {
                        throw TOMLError(
                            message: "key \"\(part)\" is a value and cannot be redefined as a table",
                            line: token.line, column: token.column
                        )
                    }
                    if existing.isArrayOfTables {
                        throw TOMLError(
                            message: "key \"\(part)\" is an array of tables and cannot be redefined as a table",
                            line: token.line, column: token.column
                        )
                    }
                    // A table created by a dotted key may not be named by an
                    // explicit [table] header (TOML 1.0).
                    if existing.createdByDottedKey {
                        throw TOMLError(
                            message: "table \"\(part)\" was created by a dotted key and cannot be redefined",
                            line: token.line, column: token.column
                        )
                    }
                    if existing.isExplicit {
                        throw TOMLError(
                            message: "duplicate table \"\(part)\"",
                            line: token.line, column: token.column
                        )
                    }
                    existing.isExplicit = true
                    return existing
                }
                let child = TableNode()
                child.isExplicit = true
                node.addChild(part, node: child)
                return child
            }
            node = try descend(node, part, at: token)
        }
        fatalError("unreachable")
    }

    /// Appends a new element to an array of tables `[[a.b]]`.
    ///
    /// The key must not exist, or must exist as an array of tables.
    func appendTable(key: [String], at token: Token) throws -> TableNode {
        var node = self
        for (i, part) in key.enumerated() {
            let isLast = i == key.count - 1
            if isLast {
                if let existing = node.children[part] {
                    if existing.leaf != nil {
                        throw TOMLError(
                            message: "key \"\(part)\" is a value and cannot be redefined as an array of tables",
                            line: token.line, column: token.column
                        )
                    }
                    if !existing.isArrayOfTables {
                        throw TOMLError(
                            message: "key \"\(part)\" is a table and cannot be redefined as an array of tables",
                            line: token.line, column: token.column
                        )
                    }
                    return existing.appendElement()
                }
                let array = TableNode()
                array.isArrayOfTables = true
                node.addChild(part, node: array)
                return array.appendElement()
            }
            node = try descend(node, part, at: token)
        }
        fatalError("unreachable")
    }

    /// Descends one level for an intermediate key part: the part must
    /// exist as a plain table, or is created implicitly. When the part is
    /// an array of tables, descends into its last (current) element, so
    /// that nested `[[a.b]]` headers extend the current element of `a`.
    private func descend(_ node: TableNode, _ part: String, at token: Token) throws -> TableNode {
        if let existing = node.children[part] {
            if existing.leaf != nil {
                throw TOMLError(
                    message: "key \"\(part)\" is a value and cannot be extended as a table",
                    line: token.line, column: token.column
                )
            }
            if existing.isArrayOfTables {
                guard let last = existing.elements.last else {
                    throw TOMLError(
                        message: "key \"\(part)\" is an empty array of tables",
                        line: token.line, column: token.column
                    )
                }
                return last
            }
            if existing.isInline {
                throw TOMLError(
                    message: "key \"\(part)\" cannot be extended as a table",
                    line: token.line, column: token.column
                )
            }
            return existing
        }
        let child = TableNode()
        node.addChild(part, node: child)
        return child
    }

    /// Adds a child with a leaf value.
    private func addLeaf(_ key: String, value: TOMLValue) {
        let node = TableNode()
        node.leaf = value
        addChild(key, node: node)
    }

    /// Appends a new table to this array of tables.
    private func appendElement() -> TableNode {
        let element = TableNode()
        element.depth = depth + 1
        elements.append(element)
        return element
    }

    /// Adds a child that is a table node.
    private func addChild(_ key: String, node: TableNode) {
        node.depth = depth + 1
        if children[key] == nil {
            order.append(key)
        }
        children[key] = node
    }
}
