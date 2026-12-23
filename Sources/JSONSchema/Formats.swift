import Foundation

/// Format validators for the `format` keyword.
///
/// Each function returns `true` if the string matches the format, `false`
/// otherwise. `format` only applies to strings; non-string instances are
/// always valid (checked by the caller).
///
/// The checks work on code points or bytes, never on `Character`: its
/// `isNumber` and `isHexDigit` also accept the digits of other scripts.
enum Formats {
    /// Whether `string` matches the named `format`.
    static func matches(_ format: String, _ string: String) -> Bool {
        switch format {
        case "date-time": return isDateTime(string)
        case "date": return isDate(string)
        case "time": return isTime(string)
        case "duration": return isDuration(string)
        case "email": return isEmail(string, unicode: false)
        case "idn-email": return isEmail(string, unicode: true)
        case "hostname", "host-name": return isHostname(string)
        case "idn-hostname": return IDNA.isHostname(string)
        case "ipv4": return isIpv4(string)
        case "ipv6": return isIpv6(string)
        case "ip-address": return isIpv4(string) || isIpv6(string)
        case "uri": return isURI(string, unicode: false)
        case "uri-reference": return isURIReference(string, unicode: false)
        case "iri": return isURI(string, unicode: true)
        case "iri-reference": return isURIReference(string, unicode: true)
        case "uri-template": return isURITemplate(string)
        case "json-pointer": return isJsonPointer(string)
        case "relative-json-pointer": return isRelativeJsonPointer(string)
        case "uuid": return isUuid(string)
        case "regex": return isRegex(string)
        case "color": return isColor(string)
        default: return true
        }
    }

    // MARK: - Dates and times (RFC 3339)

    /// `YYYY-MM-DD'T'HH:MM:SS(.frac)?(Z|±HH:MM)`, with real calendar values.
    static func isDateTime(_ s: String) -> Bool {
        let c = Array(s.utf8)
        guard c.count > 11, c[10] == UInt8(ascii: "T") || c[10] == UInt8(ascii: "t") else { return false }
        return isDate(c[..<10]) && isTime(c[11...])
    }

    static func isDate(_ s: String) -> Bool { isDate(Array(s.utf8)[...]) }

    private static func isDate(_ s: ArraySlice<UInt8>) -> Bool {
        var scan = ByteScanner(s)
        guard let year = scan.number(digits: 4), scan.skip("-"), let month = scan.number(digits: 2),
              scan.skip("-"), let day = scan.number(digits: 2), scan.isAtEnd else { return false }
        let isLeapYear = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, isLeapYear ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return (1...12).contains(month) && (1...lengths[month - 1]).contains(day)
    }

    static func isTime(_ s: String) -> Bool { isTime(Array(s.utf8)[...]) }

    private static func isTime(_ s: ArraySlice<UInt8>) -> Bool {
        var scan = ByteScanner(s)
        guard let hour = scan.number(digits: 2), scan.skip(":"), let minute = scan.number(digits: 2),
              scan.skip(":"), let second = scan.number(digits: 2),
              hour <= 23, minute <= 59, second <= 60 else { return false }
        if scan.skip("."), scan.skipDigits() == 0 { return false }
        var offset = 0
        if !scan.skip("Z") && !scan.skip("z") {
            let isNegative = scan.skip("-")
            guard isNegative || scan.skip("+"), let hours = scan.number(digits: 2), scan.skip(":"),
                  let minutes = scan.number(digits: 2), hours <= 23, minutes <= 59 else { return false }
            offset = (hours * 60 + minutes) * (isNegative ? -1 : 1)
        }
        guard scan.isAtEnd else { return false }
        // A leap second is the last second of a day in UTC.
        return second < 60 || (hour * 60 + minute - offset + 1440) % 1440 == 1439
    }

    /// A duration as in RFC 3339, Appendix A. Units run from large to small
    /// without a gap, so `P1Y2D` is not one.
    static func isDuration(_ s: String) -> Bool {
        var scan = ByteScanner(Array(s.utf8)[...])
        guard scan.skip("P") else { return false }
        /// Reads numbers with consecutive units, starting at any of them.
        /// Returns how many it read, or nil when something else follows a
        /// number.
        func read(_ units: [Unicode.Scalar]) -> Int? {
            var count = 0
            for unit in units {
                let start = scan
                if scan.skipDigits() > 0, scan.skip(unit) {
                    count += 1
                } else {
                    scan = start
                    if count > 0 { break }
                }
            }
            return count
        }
        let start = scan
        if scan.skipDigits() > 0, scan.skip("W") { return scan.isAtEnd }
        scan = start
        guard let dates = read(["Y", "M", "D"]) else { return false }
        if scan.isAtEnd { return dates > 0 }
        guard scan.skip("T"), let times = read(["H", "M", "S"]) else { return false }
        return times > 0 && scan.isAtEnd
    }

    // MARK: - JSON Pointer (RFC 6901)

    static func isJsonPointer(_ s: String) -> Bool { isJsonPointer(Array(s.utf8)[...]) }

    private static func isJsonPointer(_ s: ArraySlice<UInt8>) -> Bool {
        guard let first = s.first else { return true }
        guard first == UInt8(ascii: "/") else { return false }
        for (i, c) in zip(s.indices, s) where c == UInt8(ascii: "~") {
            guard i + 1 < s.endIndex, s[i + 1] == UInt8(ascii: "0") || s[i + 1] == UInt8(ascii: "1") else { return false }
        }
        return true
    }

    /// A number without leading zeros, then `#` or a JSON Pointer.
    static func isRelativeJsonPointer(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        var scan = ByteScanner(bytes[...])
        let digits = scan.skipDigits()
        guard digits > 0, digits == 1 || bytes[0] != UInt8(ascii: "0") else { return false }
        let rest = bytes[digits...]
        return rest.elementsEqual("#".utf8) || isJsonPointer(rest)
    }

    // MARK: - UUID, regex and color

    static func isUuid(_ s: String) -> Bool {
        let groups = s.utf8.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)
        return groups.map(\.count) == [8, 4, 4, 4, 12] && groups.allSatisfy { $0.allSatisfy(isHexDigit) }
    }

    /// Whether `s` is a valid ECMA-262 regular expression.
    static func isRegex(_ s: String) -> Bool {
        guard let translated = ECMAPattern.translate(s) else { return false }
        if (try? NSRegularExpression(pattern: translated)) != nil { return true }
        // ICU wants lookbehinds of a bounded length; ECMA-262 does not.
        return s.contains("(?<=") || s.contains("(?<!")
    }

    /// A CSS hexadecimal color.
    static func isColor(_ s: String) -> Bool {
        let c = Array(s.utf8)
        return c.first == UInt8(ascii: "#") && [4, 7, 9].contains(c.count) && c.dropFirst().allSatisfy(isHexDigit)
    }

    // MARK: - Helpers

    static func isDigit(_ c: UInt8) -> Bool { (0x30...0x39).contains(c) }
    static func isLetter(_ c: UInt8) -> Bool { (0x61...0x7A).contains(c | 0x20) }
    static func isHexDigit(_ c: UInt8) -> Bool { isDigit(c) || (0x61...0x66).contains(c | 0x20) }
}

/// Reads fixed syntax from bytes.
struct ByteScanner {
    private var rest: ArraySlice<UInt8>

    init(_ bytes: ArraySlice<UInt8>) { rest = bytes }

    var isAtEnd: Bool { rest.isEmpty }

    /// Skips `c`, which must be ASCII, if it comes next.
    mutating func skip(_ c: Unicode.Scalar) -> Bool {
        guard rest.first == UInt8(ascii: c) else { return false }
        rest.removeFirst()
        return true
    }

    /// Skips the digits that come next and returns how many there were.
    mutating func skipDigits() -> Int {
        let digits = rest.prefix(while: Formats.isDigit)
        rest = rest[digits.endIndex...]
        return digits.count
    }

    /// Reads a number of exactly `digits` digits.
    mutating func number(digits: Int) -> Int? {
        let text = rest.prefix(digits)
        guard text.count == digits, text.allSatisfy(Formats.isDigit) else { return nil }
        rest = rest[text.endIndex...]
        return text.reduce(0) { $0 * 10 + Int($1 - 0x30) }
    }
}
