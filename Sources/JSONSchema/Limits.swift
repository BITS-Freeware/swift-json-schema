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
    /// against. Default `Int.max` (no limit), so long strings with a
    /// `pattern` validate as before; `maxRegexSeconds` still bounds each
    /// match. Set a limit for untrusted input, such as 10,000.
    public var maxRegexInputLength: Int
    /// The longest one regular expression match may run, in seconds. A match
    /// that takes longer is abandoned (catastrophic backtracking) and reported
    /// as `ValidationLimitError.regexTimedOut`. Default 0.5.
    public var maxRegexSeconds: Double

    public init(maxDepth: Int = 256, maxPatternLength: Int = 1_000, maxRegexInputLength: Int = .max, maxRegexSeconds: Double = 0.5) {
        self.maxDepth = maxDepth
        self.maxPatternLength = maxPatternLength
        self.maxRegexInputLength = maxRegexInputLength
        self.maxRegexSeconds = maxRegexSeconds
    }
}

/// Why a validation could not be completed.
public enum ValidationLimitError: Error, Equatable, CustomStringConvertible, Sendable {
    /// Schema evaluation went deeper than `ValidationLimits.maxDepth`.
    case depthExceeded(limit: Int)
    /// A `pattern` / `patternProperties` expression is invalid or too long.
    case unusablePattern(String)
    /// A regular expression match ran longer than
    /// `ValidationLimits.maxRegexSeconds` (catastrophic backtracking).
    case regexTimedOut(seconds: Double)
    /// A string was longer than `ValidationLimits.maxRegexInputLength`.
    case regexInputTooLong(limit: Int)
    /// A `$ref`, `$dynamicRef` or `$recursiveRef` names a schema that
    /// `SchemaResolver` does not know.
    case unresolvedReference(String)

    public var description: String {
        switch self {
        case .depthExceeded(let limit): return "schema nesting deeper than \(limit)"
        case .unusablePattern(let p): return "unusable regular expression: \(p)"
        case .regexTimedOut(let seconds): return "regular expression match took longer than \(seconds) seconds"
        case .regexInputTooLong(let limit): return "string longer than \(limit) is too long for a regular expression"
        case .unresolvedReference(let ref): return "unresolvable reference \(ref)"
        }
    }

    /// The keyword that the detailed output reports the failure under.
    var keyword: String {
        switch self {
        case .depthExceeded: return "depth"
        case .unusablePattern, .regexTimedOut, .regexInputTooLong: return "pattern"
        case .unresolvedReference: return "$ref"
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
        var value = value
        value.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }
}

/// A process-wide cache of compiled regular expressions.
final class RegexCache: @unchecked Sendable {
    static let shared = RegexCache()
    private let lock = NSLock()
    // Keyed by exact scalars: canonically equivalent patterns can differ to ICU.
    private var entries: [ScalarKey: NSRegularExpression?] = [:]
    private static let capacity = 512

    /// The compiled expression for `pattern`, or nil when it is invalid or
    /// longer than `maxLength`.
    func regex(for pattern: String, maxLength: Int) -> NSRegularExpression? {
        if pattern.utf16.count > maxLength { return nil }
        lock.lock()
        if let hit = entries[ScalarKey(pattern)] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let compiled = ECMAPattern.translate(pattern).flatMap { try? NSRegularExpression(pattern: $0) }
        lock.lock()
        if entries.count >= Self.capacity { entries.removeAll() }
        entries[ScalarKey(pattern)] = compiled
        lock.unlock()
        return compiled
    }
}

extension ValidationLimits {
    /// Whether `regex` matches `string`, or nil (recording a failure in `box`)
    /// when the string is too long, or the match runs past `maxRegexSeconds`.
    /// Once a match has timed out in `box`, later matches are skipped, so one
    /// validation call spends at most about one timeout on regular expressions.
    func match(_ regex: NSRegularExpression, _ string: String, box: LimitBox?) -> Bool? {
        guard string.utf16.count <= maxRegexInputLength else {
            box?.record(.regexInputTooLong(limit: maxRegexInputLength))
            return nil
        }
        if let failure = box?.failure, case .regexTimedOut = failure { return nil }
        let deadline = Date().addingTimeInterval(maxRegexSeconds)
        var found = false
        var timedOut = false
        // `reportProgress` makes the engine call back while it backtracks, so
        // the match can be abandoned.
        regex.enumerateMatches(in: string, options: [.reportProgress], range: NSRange(string.startIndex..., in: string)) { result, _, stop in
            if result != nil {
                found = true
                stop.pointee = true
            } else if Date() >= deadline {
                timedOut = true
                stop.pointee = true
            }
        }
        if timedOut && !found {
            box?.record(.regexTimedOut(seconds: maxRegexSeconds))
            return nil
        }
        return found
    }

    /// The cached expression for `pattern`, recording a failure when unusable.
    func compile(_ pattern: String, box: LimitBox?) -> NSRegularExpression? {
        if let r = RegexCache.shared.regex(for: pattern, maxLength: maxPatternLength) { return r }
        box?.record(.unusablePattern(pattern))
        return nil
    }
}
