import Foundation
@testable import TOML

/// Writes a value as a TOML document without using the library's encoder,
/// choosing at random among the equivalent forms TOML allows: table headers,
/// `[[array of tables]]`, dotted keys, inline tables, basic, literal and
/// multi-line strings, signed and radix integers with underscores, several
/// float spellings, `t`/space/`z` in date-times, multi-line arrays, blank
/// lines and comments.
struct PropertyDocumentWriter {
    var rng: RoundTripFuzzTests.SplitMix64

    init(rng: RoundTripFuzzTests.SplitMix64) { self.rng = rng }

    mutating func document(_ root: [String: TOMLValue]) -> String {
        var out = ""
        section([], root, into: &out)
        return out
    }

    // MARK: - Sections

    private enum Deferred { case table([String: TOMLValue]), arrayOfTables([[String: TOMLValue]]) }

    private mutating func section(_ path: [String], _ table: [String: TOMLValue], into out: inout String) {
        var deferred: [(String, Deferred)] = []
        for key in table.keys.sorted() {
            let value = table[key]!
            if case .table(let t) = value {
                switch rng.int(3) {
                case 0: out += line(self.key(key) + " = " + inlineTable(t))
                case 1 where !t.isEmpty: dotted([key], t, into: &out)
                default: deferred.append((key, .table(t)))
                }
            } else if case .array(let a) = value, let tables = tablesOf(a), rng.int(2) == 0 {
                deferred.append((key, .arrayOfTables(tables)))
            } else {
                out += line(self.key(key) + " = " + render(value, inline: false))
            }
        }
        for (key, item) in deferred {
            let header = (path + [key]).map { self.key($0) }.joined(separator: rng.pick([".", " . "]))
            switch item {
            case .table(let t):
                out += "[" + header + "]" + comment() + "\n"
                section(path + [key], t, into: &out)
            case .arrayOfTables(let tables):
                for t in tables {
                    out += "[[" + header + "]]" + comment() + "\n"
                    section(path + [key], t, into: &out)
                }
            }
        }
    }

    /// Writes a non-empty table as dotted keys in the current section.
    private mutating func dotted(_ prefix: [String], _ table: [String: TOMLValue], into out: inout String) {
        for key in table.keys.sorted() {
            let value = table[key]!
            if case .table(let t) = value, !t.isEmpty, rng.int(2) == 0 {
                dotted(prefix + [key], t, into: &out)
            } else {
                let name = (prefix + [key]).map { self.key($0) }.joined(separator: ".")
                out += line(name + " = " + render(value, inline: false))
            }
        }
    }

    private func tablesOf(_ array: [TOMLValue]) -> [[String: TOMLValue]]? {
        guard !array.isEmpty else { return nil }
        var tables: [[String: TOMLValue]] = []
        for v in array {
            guard case .table(let t) = v else { return nil }
            tables.append(t)
        }
        return tables
    }

    private mutating func line(_ text: String) -> String {
        (rng.int(6) == 0 ? "\n" : "") + text + comment() + "\n"
    }

    private mutating func comment() -> String {
        rng.int(4) == 0 ? rng.pick([" # note", "\t#", " # é \u{FEFF} [x] = \"y\""]) : ""
    }

    // MARK: - Keys

    mutating func key(_ k: String) -> String {
        let bare = !k.isEmpty && k.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "_" || $0 == "-"
        }
        if bare && rng.int(4) != 0 { return k }
        if literalSafe(k) && rng.int(2) == 0 { return "'" + k + "'" }
        return basic(k)
    }

    // MARK: - Values

    private mutating func render(_ value: TOMLValue, inline: Bool) -> String {
        switch value {
        case .string(let s): return string(s, inline: inline)
        case .integer(let i): return integer(i)
        case .float(let f): return float(f)
        case .bool(let b): return b ? "true" : "false"
        case .dateTime(let s): return dateTime(s, lowerZ: true)
        case .localDateTime(let s): return dateTime(s, lowerZ: false)
        case .localDate(let s), .localTime(let s): return s
        case .array(let a):
            let items = a.map { render($0, inline: inline) }
            if !inline && rng.int(3) == 0 {
                return "[\n" + items.map { "  " + $0 + ",\(comment())\n" }.joined() + "]"
            }
            return "[" + items.joined(separator: ", ") + (rng.int(4) == 0 && !items.isEmpty ? ",]" : "]")
        case .table(let t):
            return inlineTable(t)
        }
    }

    private mutating func inlineTable(_ t: [String: TOMLValue]) -> String {
        if t.isEmpty { return rng.pick(["{}", "{ }"]) }
        let pairs = t.keys.sorted().map { key($0) + " = " + render(t[$0]!, inline: true) }
        return "{ " + pairs.joined(separator: ", ") + " }"
    }

    private func literalSafe(_ s: String) -> Bool {
        s.unicodeScalars.allSatisfy { $0 != "'" && ($0 == "\t" || ($0.value >= 0x20 && $0.value != 0x7F)) }
    }

    private mutating func string(_ s: String, inline: Bool) -> String {
        switch rng.int(4) {
        case 0 where literalSafe(s):
            return "'" + s + "'"
        case 1 where !inline:
            // Multi-line basic; the newline after the delimiter is trimmed.
            return "\"\"\"\n" + escaped(s, rawNewlines: true) + "\"\"\""
        case 2 where !inline && !s.contains("'''") && !s.hasSuffix("'")
            && s.unicodeScalars.allSatisfy({ $0 == "\t" || $0 == "\n" || ($0.value >= 0x20 && $0.value != 0x7F) }):
            return "'''\n" + s + "'''"
        default:
            return basic(s)
        }
    }

    private mutating func basic(_ s: String) -> String { "\"" + escaped(s, rawNewlines: false) + "\"" }

    private mutating func escaped(_ s: String, rawNewlines: Bool) -> String {
        var out = ""
        for c in s.unicodeScalars {
            switch c {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += rawNewlines ? "\n" : "\\n"
            case "\t": out += rng.int(2) == 0 ? "\t" : "\\t"
            case "\r": out += "\\r"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if c.value < 0x20 || c.value == 0x7F || (c.value > 0x7F && rng.int(3) == 0) {
                    out += c.value > 0xFFFF || rng.int(2) == 0
                        ? "\\U" + hex(c.value, width: 8) : "\\u" + hex(c.value, width: 4)
                } else {
                    out.unicodeScalars.append(c)
                }
            }
        }
        return out
    }

    private mutating func hex(_ v: UInt32, width: Int) -> String {
        let h = String(v, radix: 16, uppercase: rng.int(2) == 0)
        return String(repeating: "0", count: width - h.count) + h
    }

    private mutating func underscored(_ digits: String) -> String {
        guard rng.int(3) == 0 else { return digits }
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0 && rng.int(3) == 0 { out += "_" }
            out.append(c)
        }
        return out
    }

    private mutating func integer(_ i: Int64) -> String {
        if i >= 0 && rng.int(3) == 0 {
            let (prefix, radix) = rng.pick([("0x", 16), ("0o", 8), ("0b", 2)])
            return prefix + underscored(String(i, radix: radix, uppercase: rng.int(2) == 0))
        }
        let magnitude = String(i.magnitude)
        return (i < 0 ? "-" : (rng.int(4) == 0 ? "+" : "")) + underscored(magnitude)
    }

    private mutating func float(_ f: Double) -> String {
        if f.isNaN { return rng.pick(["nan", "+nan", "-nan"]) }
        if f.isInfinite { return f < 0 ? "-inf" : rng.pick(["inf", "+inf"]) }
        if f == 0 { return (f.sign == .minus ? "-" : rng.pick(["", "+"])) + rng.pick(["0.0", "0e0", "0E+00", "0.000e-5"]) }
        // Swift's shortest round-trip form is valid TOML once it has a '.'
        // or an exponent; vary the exponent's spelling.
        var text = "\(f)"
        if !text.contains(".") && !text.contains("e") { text += ".0" }
        if rng.int(2) == 0 { text = text.replacingOccurrences(of: "e", with: "E") }
        if f > 0 && rng.int(4) == 0 { text = "+" + text }
        return text
    }

    private mutating func dateTime(_ s: String, lowerZ: Bool) -> String {
        var text = s.replacingOccurrences(of: "T", with: rng.pick(["T", "t", " "]))
        if lowerZ && rng.int(2) == 0 { text = text.replacingOccurrences(of: "Z", with: "z") }
        return text
    }
}
