import Foundation

/// Classifies a raw atom (bare key, number, boolean, or date/time) into a
/// `TOMLValue` when it appears in a value position.
///
/// The lexer hands the parser the raw source text of an atom; the parser
/// decides from the text which kind of value it is.
enum ValueParser {
    /// Parses an atom into a scalar value.
    ///
    /// - Parameter atom: the raw source text of the atom.
    /// - Returns: the classified value.
    /// - Throws: `TOMLError` if the atom is not a valid value.
    static func value(from atom: String) throws -> TOMLValue {
        // Booleans.
        if atom == "true" { return .bool(true) }
        if atom == "false" { return .bool(false) }

        // Special floats: inf and nan (optionally signed).
        if let special = specialFloat(atom) { return .float(special) }

        // Integers and floats.
        if let number = parseNumber(atom) { return number }

        // Dates and times.
        if let dateTime = parseDateTime(atom) { return dateTime }

        throw TOMLError(message: "invalid value: \"\(atom)\"")
    }

    // MARK: - Special floats

    private static func specialFloat(_ atom: String) -> Double? {
        let body: String
        var negative = false
        if let first = atom.first, first == "+" || first == "-" {
            negative = first == "-"
            body = String(atom.dropFirst())
        } else {
            body = atom
        }
        switch body {
        case "inf", "infinity":
            return negative ? -.infinity : .infinity
        case "nan":
            return .nan
        default:
            return nil
        }
    }

    // MARK: - Numbers

    /// Parses an integer or float atom. Returns `nil` if the atom is not a
    /// valid TOML number.
    private static func parseNumber(_ atom: String) -> TOMLValue? {
        // Optional leading sign (only valid at the very start).
        var body = atom
        var signed = false
        if let f = body.first, f == "+" || f == "-" {
            signed = true
            body = String(body.dropFirst())
        }
        guard !body.isEmpty else { return nil }

        // Hex / octal / binary integers (never signed).
        if body.count >= 3,
           body.hasPrefix("0x") || body.hasPrefix("0o") || body.hasPrefix("0b") {
            guard !signed else { return nil }
            let (radix, prefixLen): (Int, Int)
            switch body.prefix(2) {
            case "0x": (radix, prefixLen) = (16, 2)
            case "0o": (radix, prefixLen) = (8, 2)
            case "0b": (radix, prefixLen) = (2, 2)
            default: return nil
            }
            let digits = String(body.dropFirst(prefixLen))
            let isRadixDigit: (UInt8) -> Bool
            switch radix {
            case 16: isRadixDigit = { isASCIIDigit($0) || ($0 | 0x20 >= 0x61 && $0 | 0x20 <= 0x66) }
            case 8: isRadixDigit = { $0 >= 0x30 && $0 <= 0x37 }
            default: isRadixDigit = { $0 == 0x30 || $0 == 0x31 }
            }
            guard validDigitRun(digits, isDigit: isRadixDigit) else { return nil }
            let cleaned = digits.replacingOccurrences(of: "_", with: "")
            guard let v = Int64(cleaned, radix: radix) else { return nil }
            return .integer(v)
        }

        // Decimal integer or float.
        var intPart = body
        var fracPart: String? = nil
        var expPart: String? = nil
        if let eIdx = body.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            intPart = String(body[..<eIdx])
            expPart = String(body[body.index(after: eIdx)...])
        }
        if let dotIdx = intPart.firstIndex(of: ".") {
            fracPart = String(intPart[intPart.index(after: dotIdx)...])
            intPart = String(intPart[..<dotIdx])
        }

        // Integer part: a valid digit run with no leading zero (except "0").
        guard validDigitRun(intPart, isDigit: isASCIIDigit) else { return nil }
        let intCleaned = intPart.replacingOccurrences(of: "_", with: "")
        if intCleaned.count > 1, intCleaned.first == "0" { return nil }

        // Fractional part: a valid digit run (at least one digit).
        if let frac = fracPart {
            guard validDigitRun(frac, isDigit: isASCIIDigit) else { return nil }
        }

        // Exponent: optional sign then a valid digit run.
        if let exp = expPart {
            var e = exp
            if let s = e.first, s == "+" || s == "-" { e = String(e.dropFirst()) }
            guard validDigitRun(e, isDigit: isASCIIDigit) else { return nil }
        }

        let isFloat = fracPart != nil || expPart != nil
        let cleaned = atom.replacingOccurrences(of: "_", with: "")
        if isFloat {
            guard let v = Double(cleaned) else { return nil }
            // Reject literals that overflow to infinity or underflow to
            // zero: the value is not representable as a finite double.
            if v.isInfinite { return nil }
            if v == 0, hasNonZeroMantissaDigit(body) { return nil }
            return .float(v)
        }
        if let v = Int64(cleaned) { return .integer(v) }
        return nil
    }

    /// Validates a digit run that may contain underscores. Underscores are
    /// allowed only between two digits (never at the ends, never doubled).
    private static func validDigitRun(_ s: String, isDigit: (UInt8) -> Bool) -> Bool {
        let chars = Array(s.utf8)
        guard !chars.isEmpty, isDigit(chars[0]), isDigit(chars[chars.count - 1]) else { return false }
        for (i, c) in chars.enumerated() {
            if c == 0x5F {
                guard i > 0, i < chars.count - 1 else { return false }
                guard isDigit(chars[i - 1]), isDigit(chars[i + 1]) else { return false }
            } else {
                guard isDigit(c) else { return false }
            }
        }
        return true
    }

    // MARK: - Dates and times

    private static func isASCIIDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }

    /// True when the digits before any exponent include a non-zero digit.
    private static func hasNonZeroMantissaDigit(_ body: String) -> Bool {
        for c in body.utf8 {
            if c == 0x65 || c == 0x45 { return false }
            if c >= 0x31 && c <= 0x39 { return true }
        }
        return false
    }

    /// Parses a date/time atom. Returns `nil` if the atom is not a date or
    /// time.
    private static func parseDateTime(_ atom: String) -> TOMLValue? {
        let s = atom
        // Normalize the date/time separator: a space is equivalent to "T".
        let normalized: String
        if let spaceIdx = s.firstIndex(of: " ") {
            normalized = s.replacingOccurrences(of: " ", with: "T", range: spaceIdx..<s.index(after: spaceIdx))
        } else {
            normalized = s
        }

        // Offset date-time: YYYY-MM-DDTHH:MM:SS[.frac](Z|±HH:MM)
        if let (date, time, offset) = splitDateTime(normalized) {
            guard validDate(date), validTime(time) else { return nil }
            if let offset {
                guard validOffset(offset) else { return nil }
                // Canonical: uppercase T, uppercase Z, offset as-is.
                let canonical = date + "T" + time + canonicalOffset(offset)
                return .dateTime(canonical)
            } else {
                return .localDateTime(date + "T" + time)
            }
        }

        // Local date: YYYY-MM-DD
        if s.count == 10, validDate(s) {
            return .localDate(s)
        }

        // Local time: HH:MM:SS[.frac]
        if validTime(s) {
            return .localTime(s)
        }

        return nil
    }

    /// Splits a normalized date-time into (date, time, offset?).
    private static func splitDateTime(_ s: String) -> (String, String, String?)? {
        // The date is the first 10 characters; the 11th must be "T".
        guard s.count >= 19 else { return nil }
        let date = String(s.prefix(10))
        let tIndex = s.index(s.startIndex, offsetBy: 10)
        guard s[tIndex] == "T" || s[tIndex] == "t" else { return nil }
        // Time starts at index 11.
        let timeStart = s.index(s.startIndex, offsetBy: 11)
        // Find the end of the time: look for Z or an offset after the seconds.
        // The time is HH:MM:SS, optionally followed by .frac, then Z or ±HH:MM.
        var inFraction = false
        var i = timeStart
        while i < s.endIndex {
            let c = s[i]
            if c == "." {
                inFraction = true
                i = s.index(after: i)
                continue
            }
            if inFraction {
                if c.isASCII, c.isNumber {
                    i = s.index(after: i)
                    continue
                } else {
                    break
                }
            }
            if c == "Z" || c == "z" || c == "+" || c == "-" {
                break
            }
            i = s.index(after: i)
        }
        let time = String(s[timeStart..<i])
        var offset: String? = nil
        if i < s.endIndex {
            offset = String(s[i...])
        }
        return (date, time, offset)
    }

    /// Canonicalizes an offset: "Z"/"z" → "Z", "±HH:MM" as-is.
    private static func canonicalOffset(_ offset: String) -> String {
        if offset == "Z" || offset == "z" { return "Z" }
        return offset
    }

    // MARK: - Validation

    private static func validDate(_ s: String) -> Bool {
        let scal = Array(s.unicodeScalars)
        guard scal.count == 10 else { return false }
        guard scal[4] == "-", scal[7] == "-" else { return false }
        for i in [0, 1, 2, 3, 5, 6, 8, 9] where !isDigit(scal[i]) { return false }
        let year = Int(String(scal[0...3].map(Character.init)))!
        let month = Int(String(scal[5...6].map(Character.init)))!
        let day = Int(String(scal[8...9].map(Character.init)))!
        guard (1...12).contains(month) else { return false }
        let maxDay: Int
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: maxDay = 31
        case 4, 6, 9, 11: maxDay = 30
        case 2:
            maxDay = isLeap(year) ? 29 : 28
        default: return false
        }
        return (1...maxDay).contains(day)
    }

    private static func validTime(_ s: String) -> Bool {
        let scal = Array(s.unicodeScalars)
        // HH:MM:SS
        guard scal.count >= 8, scal[2] == ":", scal[5] == ":" else { return false }
        for i in [0, 1, 3, 4, 6, 7] where !isDigit(scal[i]) { return false }
        let hour = Int(String(scal[0...1].map(Character.init)))!
        let minute = Int(String(scal[3...4].map(Character.init)))!
        let second = Int(String(scal[6...7].map(Character.init)))!
        guard hour <= 23, minute <= 59 else { return false }
        // Second can be 60 (leap second) per TOML spec.
        guard second <= 60 else { return false }
        // Optional fractional part.
        if scal.count > 8 {
            guard scal[8] == "." else { return false }
            for c in scal[9...] where !isDigit(c) { return false }
        }
        return true
    }

    private static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    /// Validates a timezone offset: "Z"/"z" or "±HH:MM" with hour 00-23 and
    /// minute 00-59.
    private static func validOffset(_ s: String) -> Bool {
        if s == "Z" || s == "z" { return true }
        let scal = Array(s.unicodeScalars)
        guard scal.count == 6, scal[0] == "+" || scal[0] == "-", scal[3] == ":" else { return false }
        for i in [1, 2, 4, 5] where !isDigit(scal[i]) { return false }
        let hour = Int(String(scal[1...2].map(Character.init)))!
        let minute = Int(String(scal[4...5].map(Character.init)))!
        return hour <= 23 && minute <= 59
    }

    private static func isDigit(_ c: Unicode.Scalar) -> Bool {
        c >= "0" && c <= "9"
    }
}
