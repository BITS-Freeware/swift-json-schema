import Foundation

/// Limits that keep validation of untrusted schemas and instances bounded.
public struct ValidationLimits: Sendable, Equatable {
    /// The deepest schema evaluation allowed (`$ref` chains and nested
    /// subschemas). Default 256.
    public var maxDepth: Int
    /// The longest `pattern` / `patternProperties` regular expression accepted,
    /// in UTF-16 code units. Default 1,000.
    public var maxPatternLength: Int
    /// The longest string (UTF-16 code units) a regular expression is run
    /// against. Default 10,000.
    public var maxRegexInputLength: Int

    public init(maxDepth: Int = 256, maxPatternLength: Int = 1_000, maxRegexInputLength: Int = 10_000) {
        self.maxDepth = maxDepth
        self.maxPatternLength = maxPatternLength
        self.maxRegexInputLength = maxRegexInputLength
    }
}

/// Why a validation could not be completed.
public enum ValidationLimitError: Error, Equatable, CustomStringConvertible, Sendable {
    /// Schema evaluation went deeper than `ValidationLimits.maxDepth`.
    case depthExceeded(limit: Int)
    /// A `pattern` / `patternProperties` expression is invalid, too long, or
    /// has nested unbounded quantifiers (a catastrophic-backtracking risk).
    case unusablePattern(String)
    /// A string was longer than `ValidationLimits.maxRegexInputLength`.
    case regexInputTooLong(limit: Int)

    public var description: String {
        switch self {
        case .depthExceeded(let limit): return "schema nesting deeper than \(limit)"
        case .unusablePattern(let p): return "unusable regular expression: \(p)"
        case .regexInputTooLong(let limit): return "string longer than \(limit) is too long for a regular expression"
        }
    }
}

/// Collects the first limit failure of one validation call.
final class LimitBox: @unchecked Sendable {
    var failure: ValidationLimitError?
    func record(_ error: ValidationLimitError) {
        if failure == nil { failure = error }
    }
}

/// A string key compared by exact Unicode scalars, not canonical equivalence.
struct ScalarKey: Hashable, Sendable {
    let value: String
    init(_ value: String) { self.value = value }
    static func == (a: ScalarKey, b: ScalarKey) -> Bool { a.value.utf8.elementsEqual(b.value.utf8) }
    func hash(into hasher: inout Hasher) {
        for byte in value.utf8 { hasher.combine(byte) }
    }
}

/// A process-wide cache of compiled regular expressions.
final class RegexCache: @unchecked Sendable {
    static let shared = RegexCache()
    private let lock = NSLock()
    private var entries: [String: NSRegularExpression?] = [:]
    private static let capacity = 512

    /// The compiled expression for `pattern`, or nil when it is invalid or
    /// risky (see `isRisky`).
    func regex(for pattern: String, maxLength: Int) -> NSRegularExpression? {
        if pattern.utf16.count > maxLength { return nil }
        lock.lock()
        if let hit = entries[pattern] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let compiled = Self.isRisky(pattern) ? nil : try? NSRegularExpression(pattern: pattern)
        lock.lock()
        if entries.count >= Self.capacity { entries.removeAll() }
        entries[pattern] = compiled
        lock.unlock()
        return compiled
    }

    /// Whether the pattern repeats a group that itself contains an unbounded
    /// repeat, such as `(a+)+` or `(\d*)*`. ICU backtracks exponentially on
    /// these. Alternation with overlapping branches inside a repeated group
    /// (`(a|aa)+`) is not detected; `maxRegexInputLength` bounds that.
    static func isRisky(_ pattern: String) -> Bool {
        let chars = Array(pattern.unicodeScalars)
        var stack: [Bool] = []   // per open group: contains an unbounded repeat
        var i = 0
        var inClass = false
        while i < chars.count {
            let c = chars[i]
            if c == "\\" { i += 2; continue }
            if inClass {
                if c == "]" { inClass = false }
                i += 1
                continue
            }
            switch c {
            case "[": inClass = true
            case "(": stack.append(false)
            case ")":
                let hadRepeat = stack.popLast() ?? false
                if hadRepeat, i + 1 < chars.count, isRepeat(chars, i + 1) { return true }
                if hadRepeat, !stack.isEmpty { stack[stack.count - 1] = true }
            case "*", "+":
                if !stack.isEmpty { stack[stack.count - 1] = true }
            case "{":
                if isUnboundedBrace(chars, i), !stack.isEmpty { stack[stack.count - 1] = true }
            default: break
            }
            i += 1
        }
        return false
    }

    private static func isRepeat(_ chars: [Unicode.Scalar], _ i: Int) -> Bool {
        switch chars[i] {
        case "*", "+": return true
        case "{": return isUnboundedBrace(chars, i)
        default: return false
        }
    }

    /// `{n,}` or `{n,m}` with a large `m`: treated as unbounded.
    private static func isUnboundedBrace(_ chars: [Unicode.Scalar], _ i: Int) -> Bool {
        var j = i + 1
        var sawComma = false
        while j < chars.count, chars[j] != "}" {
            if chars[j] == "," { sawComma = true }
            else if !("0"..."9").contains(chars[j]) { return false }
            j += 1
        }
        return j < chars.count && sawComma
    }
}

extension ValidationLimits {
    /// Whether `regex` matches `string`, or nil (recording a failure in `box`)
    /// when the string is too long to run safely.
    func match(_ regex: NSRegularExpression, _ string: String, box: LimitBox?) -> Bool? {
        guard string.utf16.count <= maxRegexInputLength else {
            box?.record(.regexInputTooLong(limit: maxRegexInputLength))
            return nil
        }
        let range = NSRange(string.startIndex..., in: string)
        return regex.firstMatch(in: string, options: [], range: range) != nil
    }

    /// The cached expression for `pattern`, recording a failure when unusable.
    func compile(_ pattern: String, box: LimitBox?) -> NSRegularExpression? {
        if let r = RegexCache.shared.regex(for: pattern, maxLength: maxPatternLength) { return r }
        box?.record(.unusablePattern(pattern))
        return nil
    }
}
