import Foundation

/// Format validators for the `format` keyword.
///
/// Each function returns `true` if the string matches the format, `false`
/// otherwise. `format` only applies to strings; non-string instances are
/// always valid (checked by the caller).
enum Formats {
    /// Whether `string` matches the named `format`.
    static func matches(_ format: String, _ string: String) -> Bool {
        switch format {
        case "date-time": return isDateTime(string)
        case "date": return isDate(string)
        case "time": return isTime(string)
        case "duration": return isDuration(string)
        case "email": return isEmail(string)
        case "idn-email": return isIdnEmail(string)
        case "hostname", "host-name": return isHostname(string)
        case "idn-hostname": return isIdnHostname(string)
        case "ipv4": return isIpv4(string)
        case "ipv6": return isIpv6(string)
        case "ip-address": return isIpv4(string) || isIpv6(string)
        case "uri": return isUri(string)
        case "uri-reference": return isUriReference(string)
        case "iri": return isIri(string)
        case "iri-reference": return isIriReference(string)
        case "uri-template": return isUriTemplate(string)
        case "json-pointer": return isJsonPointer(string)
        case "relative-json-pointer": return isRelativeJsonPointer(string)
        case "uuid": return isUuid(string)
        case "regex": return isRegex(string)
        case "color": return isColor(string)
        default: return true
        }
    }

    // MARK: - Date-Time (RFC 3339, with RFC 9557 suffix)

    static func isDateTime(_ s: String) -> Bool {
        var core = s
        if let bracketIdx = s.firstIndex(of: "[") {
            let suffix = String(s[bracketIdx...])
            guard suffix.hasSuffix("]") else { return false }
            let inner = String(suffix.dropFirst().dropLast())
            guard isValidTzid(inner) else { return false }
            core = String(s[..<bracketIdx])
        }
        return isRfc3339DateTime(core)
    }

    /// RFC 3339 date-time: `YYYY-MM-DD'T'HH:MM:SS(.frac)?(Z|±HH:MM)`.
    /// The date and time must be real calendar values (leap seconds allowed).
    static func isRfc3339DateTime(_ s: String) -> Bool {
        let c = Array(s)
        guard c.count >= 20 else { return false }
        guard isDigits(c, 0, 4), c[4] == "-", isDigits(c, 5, 2), c[7] == "-", isDigits(c, 8, 2) else {
            return false
        }
        guard let y = int(c, 0, 4), let m = int(c, 5, 2), let d = int(c, 8, 2) else { return false }
        guard parseDate(year: y, month: m, day: d) else { return false }
        guard c[10] == "T" || c[10] == "t" else { return false }
        guard isDigits(c, 11, 2), c[13] == ":", isDigits(c, 14, 2), c[16] == ":", isDigits(c, 17, 2) else {
            return false
        }
        guard let h = int(c, 11, 2), let mi = int(c, 14, 2), let se = int(c, 17, 2) else { return false }
        guard parseTime(hour: h, minute: mi, second: se) else { return false }
        var i = 19
        if i < c.count && c[i] == "." {
            i += 1
            var frac = 0
            while i < c.count && c[i].isNumber { i += 1; frac += 1 }
            guard frac >= 1 else { return false }
        }
        guard i < c.count else { return false }
        if c[i] == "Z" || c[i] == "z" {
            return i == c.count - 1
        }
        guard c[i] == "+" || c[i] == "-" else { return false }
        guard i + 6 == c.count, isDigits(c, i + 1, 2), c[i + 3] == ":", isDigits(c, i + 4, 2) else {
            return false
        }
        guard let oh = int(c, i + 1, 2), let om = int(c, i + 4, 2) else { return false }
        return oh <= 23 && om <= 59
    }

    static func isDate(_ s: String) -> Bool {
        let c = Array(s)
        guard c.count == 10, isDigits(c, 0, 4), c[4] == "-", isDigits(c, 5, 2), c[7] == "-", isDigits(c, 8, 2) else {
            return false
        }
        guard let y = int(c, 0, 4), let m = int(c, 5, 2), let d = int(c, 8, 2) else { return false }
        return parseDate(year: y, month: m, day: d)
    }

    static func isTime(_ s: String) -> Bool {
        let c = Array(s)
        guard c.count >= 8, isDigits(c, 0, 2), c[2] == ":", isDigits(c, 3, 2), c[5] == ":", isDigits(c, 6, 2) else {
            return false
        }
        guard let h = int(c, 0, 2), let mi = int(c, 3, 2), let se = int(c, 6, 2) else { return false }
        guard parseTime(hour: h, minute: mi, second: se) else { return false }
        var i = 8
        if i < c.count && c[i] == "." {
            i += 1
            var frac = 0
            while i < c.count && c[i].isNumber { i += 1; frac += 1 }
            guard frac >= 1 else { return false }
        }
        guard i < c.count else { return false }
        if c[i] == "Z" || c[i] == "z" {
            // Leap second only valid at UTC 23:59:60.
            if se == 60 { return h == 23 && mi == 59 && i == c.count - 1 }
            return i == c.count - 1
        }
        guard c[i] == "+" || c[i] == "-" else { return false }
        guard i + 6 == c.count, isDigits(c, i + 1, 2), c[i + 3] == ":", isDigits(c, i + 4, 2) else {
            return false
        }
        guard let oh = int(c, i + 1, 2), let om = int(c, i + 4, 2) else { return false }
        guard oh <= 23 && om <= 59 else { return false }
        if se == 60 {
            // Leap second only valid when the UTC time is 23:59:60, i.e. the
            // UTC instant is exactly midnight (0 mod 86400 seconds).
            let offsetMin = oh * 60 + om
            let sign: Int = c[i] == "+" ? 1 : -1
            let utcSec = h * 3600 + mi * 60 + se - sign * offsetMin * 60
            return utcSec % 86400 == 0
        }
        return true
    }

    /// Whether (year, month, day) is a real calendar date.
    static func parseDate(year: Int, month: Int, day: Int) -> Bool {
        guard month >= 1 && month <= 12 else { return false }
        let daysInMonth: Int
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: daysInMonth = 31
        case 4, 6, 9, 11: daysInMonth = 30
        case 2: daysInMonth = isLeapYear(year) ? 29 : 28
        default: return false
        }
        return day >= 1 && day <= daysInMonth
    }

    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    /// Whether (hour, minute, second) is a valid time (leap second allowed).
    static func parseTime(hour: Int, minute: Int, second: Int) -> Bool {
        guard hour >= 0 && hour <= 23 else { return false }
        guard minute >= 0 && minute <= 59 else { return false }
        guard second >= 0 && second <= 60 else { return false }
        if second == 60 { return hour == 23 && minute == 59 }
        return true
    }

    /// Validate an RFC 9557 timezone identifier (the text inside `[...]`).
    static func isValidTzid(_ s: String) -> Bool {
        let c = Array(s)
        if c.count == 1 && (c[0] == "Z" || c[0] == "z") { return true }
        if c.count == 6, (c[0] == "+" || c[0] == "-"), isDigits(c, 1, 2), c[3] == ":", isDigits(c, 4, 2) {
            guard let oh = int(c, 1, 2), let om = int(c, 4, 2) else { return false }
            return oh <= 23 && om <= 59
        }
        guard !s.isEmpty else { return false }
        let separators: Set<Character> = ["-", "_", ".", "/", "!"]
        for ch in s {
            if ch.isLetter || ch.isNumber { continue }
            if separators.contains(ch) { continue }
            return false
        }
        let first = s.first!, last = s.last!
        if separators.contains(first) || separators.contains(last) { return false }
        return true
    }

    // MARK: - Duration (ISO 8601)

    static func isDuration(_ s: String) -> Bool {
        let c = Array(s)
        guard c.count >= 2, c[0] == "P" else { return false }
        var i = 1
        // Read a non-negative integer at position i; returns false if none.
        func readNumber() -> Bool {
            var n = 0
            while i < c.count && c[i].isNumber { i += 1; n += 1 }
            return n >= 1
        }
        // Read a number followed by the unit character `u`. On a mismatch the
        // position is restored so the caller can try the next unit.
        func readUnit(_ u: Character) -> Bool {
            let start = i
            guard readNumber() else { return false }
            guard i < c.count && c[i] == u else { i = start; return false }
            i += 1
            return true
        }
        var hasY = false, hasM = false, hasD = false, hasW = false
        var hasH = false, hasMin = false, hasS = false
        // Date part: Y, M, D, W in order, each optional.
        if i < c.count, c[i].isNumber {
            hasY = readUnit("Y")
            hasM = readUnit("M")
            hasD = readUnit("D")
            hasW = readUnit("W")
        }
        // Weeks cannot be combined with any other unit.
        if hasW {
            return !hasY && !hasM && !hasD && i == c.count
        }
        // Time part: T followed by H, M, S in order, each optional.
        if i < c.count, c[i] == "T" {
            i += 1
            hasH = readUnit("H")
            hasMin = readUnit("M")
            hasS = readUnit("S")
        }
        // Everything must be consumed (no trailing garbage).
        guard i == c.count else { return false }
        // Date-part combination rules.
        if hasY && hasD && !hasM { return false }
        // Time-part combination rules.
        if hasH && hasS && !hasMin { return false }
        return hasY || hasM || hasD || hasH || hasMin || hasS
    }

    // MARK: - Email (RFC 5322, simplified)

    static func isEmail(_ s: String) -> Bool {
        guard let atIdx = s.lastIndex(of: "@") else { return false }
        let local = String(s[..<atIdx])
        let domain = String(s[s.index(after: atIdx)...])
        guard !local.isEmpty, !domain.isEmpty else { return false }
        guard isValidLocalPart(local) else { return false }
        return isValidDomain(domain)
    }

    static func isIdnEmail(_ s: String) -> Bool {
        guard let atIdx = s.lastIndex(of: "@") else { return false }
        let local = String(s[..<atIdx])
        let domain = String(s[s.index(after: atIdx)...])
        guard !local.isEmpty, !domain.isEmpty else { return false }
        guard isValidLocalPart(local, allowUnicode: true) else { return false }
        return isIdnHostname(domain)
    }

    /// RFC 5322 local-part: dot-atom or quoted-string.
    static func isValidLocalPart(_ s: String, allowUnicode: Bool = false) -> Bool {
        if s.hasPrefix("\"") {
            guard s.hasSuffix("\""), s.count >= 2 else { return false }
            let inner = Array(s.dropFirst().dropLast())
            var i = 0
            while i < inner.count {
                if inner[i] == "\\" {
                    i += 2
                    continue
                }
                i += 1
            }
            return i == inner.count
        }
        let c = Array(s)
        guard !c.isEmpty else { return false }
        if c.first == "." || c.last == "." { return false }
        for i in 0..<c.count {
            if c[i] == "." {
                if i + 1 < c.count && c[i + 1] == "." { return false }
                continue
            }
            if !isAtext(c[i], allowUnicode: allowUnicode) { return false }
        }
        return true
    }

    static func isAtext(_ ch: Character, allowUnicode: Bool = false) -> Bool {
        if ch.isASCII {
            return ch.isLetter || ch.isNumber ||
                ["!", "#", "$", "%", "&", "'", "*", "+", "-", "/", "=", "?", "^", "_", "`", "{", "|", "}", "~"].contains(ch)
        }
        return allowUnicode && (ch.isLetter || ch.isNumber)
    }

    /// RFC 5322 domain: dot-atom of labels or a domain-literal [..].
    static func isValidDomain(_ s: String) -> Bool {
        if s.hasPrefix("[") {
            guard s.hasSuffix("]"), s.count >= 2 else { return false }
            let inner = String(s.dropFirst().dropLast())
            return isIpv4(inner) || isIpv6(inner) || isValidLocalPart(inner)
        }
        return isHostname(s)
    }

    // MARK: - Hostname (RFC 1123)

    static func isHostname(_ s: String) -> Bool {
        guard s.count < 255 else { return false }
        let labels = s.split(separator: ".").map(String.init)
        guard !labels.isEmpty else { return false }
        for label in labels {
            guard label.count >= 1 && label.count <= 63 else { return false }
            guard !label.hasPrefix("-") && !label.hasSuffix("-") else { return false }
            for ch in label {
                if !ch.isASCII || !ch.isLetter && !ch.isNumber && ch != "-" {
                    return false
                }
            }
        }
        return true
    }

    static func isIdnHostname(_ s: String) -> Bool {
        guard s.count < 255 else { return false }
        let labels = s.split(separator: ".").map(String.init)
        guard !labels.isEmpty else { return false }
        for label in labels {
            guard label.count >= 1 && label.count <= 63 else { return false }
            guard !label.hasPrefix("-") && !label.hasSuffix("-") else { return false }
            for ch in label {
                if !ch.isLetter && !ch.isNumber && ch != "-" {
                    return false
                }
            }
        }
        return true
    }

    // MARK: - IP Addresses

    static func isIpv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4 else { return false }
        for part in parts {
            guard !part.isEmpty, part.count <= 3 else { return false }
            for ch in part where !(ch >= "0" && ch <= "9") { return false }
            if part.count > 1 && part.hasPrefix("0") { return false }
            guard let n = Int(part), n >= 0 && n <= 255 else { return false }
        }
        return true
    }

    static func isIpv6(_ s: String) -> Bool {
        // Only hex digits, colons and dots are allowed.
        for ch in s where !(ch.isHexDigit || ch == ":" || ch == ".") { return false }
        // A run of three or more colons is never valid.
        if s.contains(":::") { return false }
        // The embedded IPv4 tail (if any) is the final d.d.d.d after a colon.
        var body = s
        var v4Count = 0
        if let v4Start = findV4TailStart(s) {
            v4Count = 2
            body = String(s[..<v4Start])
        }
        // A group is 1-4 hex digits.
        func validHex(_ g: String) -> Bool {
            guard g.count >= 1 && g.count <= 4 else { return false }
            for ch in g where !ch.isHexDigit { return false }
            return true
        }
        func groups(_ t: String) -> [String] {
            t.split(separator: ":").map(String.init)
        }
        if s.contains("::") {
            // Exactly one "::" (a run of 3+ colons is invalid).
            let pieces = body.split(separator: "::", omittingEmptySubsequences: false).map(String.init)
            guard pieces.count == 2 else { return false }
            let left = pieces[0].isEmpty ? [] : groups(pieces[0])
            let right = pieces[1].isEmpty ? [] : groups(pieces[1])
            for g in left + right where !validHex(g) { return false }
            // "::" stands for at least one zero group, so the explicit
            // groups must be fewer than 8.
            return left.count + right.count + v4Count < 8
        }
        let gs = body.isEmpty ? [] : groups(body)
        for g in gs where !validHex(g) { return false }
        return gs.count + v4Count == 8
    }

    /// Index of the `:` that starts an IPv4 tail, or nil.
    private static func findV4TailStart(_ s: String) -> String.Index? {
        let c = Array(s)
        guard c.count >= 8 else { return nil }
        // The v4 tail is 7–15 chars of d.d.d.d at the end.
        for len in 7...15 {
            guard c.count >= len else { continue }
            let start = c.count - len
            guard start > 0, c[start - 1] == ":" else { continue }
            let tail = String(c[start...].map(Character.init))
            if isIpv4(tail) {
                // Return the index of the ':' before the tail
                return s.index(s.startIndex, offsetBy: start - 1)
            }
        }
        return nil
    }

    // MARK: - URI / IRI (RFC 3986 / RFC 3987)

    static func isUri(_ s: String) -> Bool {
        guard let colonIdx = s.firstIndex(of: ":") else { return false }
        let scheme = String(s[..<colonIdx])
        guard let first = scheme.first, first.isLetter else { return false }
        for ch in scheme.dropFirst() where !ch.isLetter && !ch.isNumber && ch != "+" && ch != "-" && ch != "." {
            return false
        }
        let rest = String(s[s.index(after: colonIdx)...])
        return isValidUriChars(rest, allowUnicode: false)
    }

    static func isUriReference(_ s: String) -> Bool {
        if isUri(s) { return true }
        return isValidUriChars(s, allowUnicode: false)
    }

    static func isIri(_ s: String) -> Bool {
        guard let colonIdx = s.firstIndex(of: ":") else { return false }
        let scheme = String(s[..<colonIdx])
        guard let first = scheme.first, first.isLetter else { return false }
        for ch in scheme.dropFirst() where !ch.isLetter && !ch.isNumber && ch != "+" && ch != "-" && ch != "." {
            return false
        }
        let rest = String(s[s.index(after: colonIdx)...])
        return isValidUriChars(rest, allowUnicode: true)
    }

    static func isIriReference(_ s: String) -> Bool {
        if isIri(s) { return true }
        return isValidUriChars(s, allowUnicode: true)
    }

    /// Whether `s` contains only legal URI characters (RFC 3986).
    static func isValidUriChars(_ s: String, allowUnicode: Bool) -> Bool {
        for ch in s {
            if ch.isLetter && ch.isASCII { continue }
            if ch.isNumber && ch.isASCII { continue }
            if "-._!~*'(),:@/?#[]%&=+$;".contains(ch) { continue }
            if allowUnicode && (ch.isLetter || ch.isNumber) { continue }
            return false
        }
        return true
    }

    static func isUriTemplate(_ s: String) -> Bool {
        for ch in s {
            if ch.isLetter && ch.isASCII { continue }
            if ch.isNumber && ch.isASCII { continue }
            if "-._!~*'(),:@/?#[]%&=+$;{}".contains(ch) { continue }
            if ch == "#" || ch == "+" || ch == ";" || ch == "?" || ch == "=" { continue }
            return false
        }
        return true
    }

    // MARK: - JSON Pointer (RFC 6901)

    static func isJsonPointer(_ s: String) -> Bool {
        if s.isEmpty { return true }
        guard s.hasPrefix("/") else { return false }
        let tokens = s.dropFirst().split(separator: "/").map(String.init)
        for token in tokens {
            let c = Array(token)
            var i = 0
            while i < c.count {
                if c[i] == "~" {
                    guard i + 1 < c.count && (c[i + 1] == "0" || c[i + 1] == "1") else { return false }
                    i += 2
                } else {
                    i += 1
                }
            }
        }
        return true
    }

    // MARK: - Relative JSON Pointer (RFC 9535)

    static func isRelativeJsonPointer(_ s: String) -> Bool {
        let c = Array(s)
        guard !c.isEmpty else { return false }
        var i = 0
        while i < c.count && c[i].isNumber { i += 1 }
        guard i >= 1 else { return false }
        if i == c.count { return true }
        guard c[i] == "/" else { return false }
        let rest = String(c[i...].map(Character.init))
        return isJsonPointer(rest)
    }

    // MARK: - UUID

    static func isUuid(_ s: String) -> Bool {
        let c = Array(s)
        guard c.count == 36 else { return false }
        let hexPositions = [0,1,2,3,4,5,6,7, 9,10,11,12, 14,15,16,17, 19,20,21,22, 24,25,26,27,28,29,30,31,32,33,34,35]
        for p in hexPositions where !c[p].isHexDigit { return false }
        for dash in [8, 13, 18, 23] where c[dash] != "-" { return false }
        return true
    }

    // MARK: - Regex (ECMA-262)

    static func isRegex(_ s: String) -> Bool {
        // An empty pattern is a valid (always-matching) regex in ECMA 262.
        if s.isEmpty { return true }
        // Invalid ECMA 262 syntax that ICU (NSRegularExpression) accepts.
        if s.contains("(?#") { return false } // inline comment group
        if hasGlobalInlineFlag(s) { return false } // (?i), (?ims), ...
        if hasInvalidControlEscape(s) { return false } // \a, \q, ...
        // Valid in ICU.
        if (try? NSRegularExpression(pattern: s)) != nil { return true }
        // Valid ECMA 262 syntax that ICU rejects.
        if s.contains("(?<=") || s.contains("(?<!") { return true } // lookbehind
        if s == "[]" || s == "[^]" { return true } // empty character class
        return false
    }

    /// Whether `s` contains a global inline flag group such as `(?i)` or
    /// `(?ims)`. These are valid in Python/PCRE but not in ECMA 262.
    private static func hasGlobalInlineFlag(_ s: String) -> Bool {
        let c = Array(s)
        var i = 0
        while i + 1 < c.count {
            if c[i] == "(" && c[i + 1] == "?" {
                // Lookahead (?=, (?!, named group/lookbehind (?< are not flags.
                if i + 2 < c.count && (c[i + 2] == "=" || c[i + 2] == "!" || c[i + 2] == "<") {
                    i += 1
                    continue
                }
                // Read the flag characters.
                var j = i + 2
                var sawFlag = false
                while j < c.count {
                    let ch = c[j]
                    if ch == "-" { j += 1; continue }
                    if ch == ")" { break }
                    if "adimnsuxy".contains(ch) { sawFlag = true; j += 1; continue }
                    break
                }
                if sawFlag && j < c.count && c[j] == ")" { return true }
            }
            i += 1
        }
        return false
    }

    /// Whether `s` contains a `\` escape that is not a valid ECMA 262 escape.
    /// ECMA 262 allows: \\, \', \", \b, \B, \d, \D, \f, \n, \r, \s, \S, \t,
    /// \v, \w, \W, \0, \xNN, \uNNNN, \u{...}, \cX, \1..\9, \k<name>, and
    /// escaped punctuation. Anything else (e.g. \a) is invalid.
    private static func hasInvalidControlEscape(_ s: String) -> Bool {
        let c = Array(s)
        var i = 0
        while i < c.count {
            if c[i] != "\\" { i += 1; continue }
            guard i + 1 < c.count else { return true } // trailing backslash
            let e = c[i + 1]
            if e == "x" {
                // \xNN
                if i + 3 < c.count, c[i + 2].isHexDigit, c[i + 3].isHexDigit { i += 4; continue }
                return true
            }
            if e == "u" {
                // \uNNNN or \u{...}
                if i + 2 < c.count && c[i + 2] == "{" {
                    var j = i + 3
                    while j < c.count && c[j] != "}" { j += 1 }
                    guard j < c.count else { return true }
                    i = j + 1
                    continue
                }
                if i + 5 < c.count, c[i + 2].isHexDigit, c[i + 3].isHexDigit, c[i + 4].isHexDigit, c[i + 5].isHexDigit {
                    i += 6
                    continue
                }
                return true
            }
            if e == "k" {
                // \k<name>
                if i + 2 < c.count && c[i + 2] == "<" {
                    var j = i + 3
                    while j < c.count && c[j] != ">" { j += 1 }
                    guard j < c.count else { return true }
                    i = j + 1
                    continue
                }
                return true
            }
            if e == "c" {
                // \cX (X is a letter)
                if i + 2 < c.count, c[i + 2].isLetter { i += 3; continue }
                return true
            }
            if e == "0" {
                // \0 must not be followed by a digit.
                if i + 2 < c.count, c[i + 2].isNumber { return true }
                i += 2
                continue
            }
            if e.isNumber { i += 2; continue } // \1..\9 backreference
            if "bBdDfnrswWtv\"'\\".contains(e) { i += 2; continue }
            // Escaped punctuation is allowed.
            if e.isPunctuation { i += 2; continue }
            return true // invalid escape such as \a
        }
        return false
    }

    // MARK: - Color (CSS)

    static func isColor(_ s: String) -> Bool {
        let c = Array(s)
        guard c.count >= 2, c[0] == "#" else { return false }
        let hex = Array(c.dropFirst())
        guard hex.count == 3 || hex.count == 6 || hex.count == 8 else { return false }
        for ch in hex where !ch.isHexDigit { return false }
        return true
    }

    // MARK: - Helpers

    /// Whether `c[i..<i+n]` are all ASCII digits.
    private static func isDigits(_ c: [Character], _ i: Int, _ n: Int) -> Bool {
        guard i + n <= c.count else { return false }
        for j in i..<(i + n) where !c[j].isNumber || !c[j].isASCII { return false }
        return true
    }

    /// Parse `c[i..<i+n]` as an Int.
    private static func int(_ c: [Character], _ i: Int, _ n: Int) -> Int? {
        guard i + n <= c.count else { return nil }
        return Int(String(c[i..<(i + n)].map(Character.init)))
    }
}
