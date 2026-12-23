/// A parsed JSON value.
///
/// Numbers keep the exact text they were parsed from (see `JSONNumber`), so
/// precision is never lost. Objects keep their key order.
public enum JSONValue: Sendable {
    case null
    case bool(Bool)
    case number(JSONNumber)
    case string(String)
    case array([JSONValue])
    case object([(String, JSONValue)])

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public var isBool: Bool {
        if case .bool = self { return true }
        return false
    }

    public var isNumber: Bool {
        if case .number = self { return true }
        return false
    }

    public var isString: Bool {
        if case .string = self { return true }
        return false
    }

    public var isArray: Bool {
        if case .array = self { return true }
        return false
    }

    public var isObject: Bool {
        if case .object = self { return true }
        return false
    }

    /// The object's keys in document order. Empty for non-objects.
    public var keys: [String] {
        guard case .object(let entries) = self else { return [] }
        return entries.map { $0.0 }
    }

    /// The value for `key` in an object, or nil.
    public subscript(key: String) -> JSONValue? {
        guard case .object(let entries) = self else { return nil }
        // Keys match by exact code points, not canonical equivalence. When a
        // key is repeated the last one wins, as in most JSON parsers.
        // `==` is quick and never false for equal code points, so it goes first.
        for entry in entries.reversed() where entry.0 == key && entry.0.utf8.elementsEqual(key.utf8) {
            return entry.1
        }
        return nil
    }

    /// The array's elements, or nil for non-arrays.
    public var elements: [JSONValue]? {
        guard case .array(let elements) = self else { return nil }
        return elements
    }
}

extension JSONValue: Equatable {
    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null):
            return true
        case (.bool(let a), .bool(let b)):
            return a == b
        case (.number(let a), .number(let b)):
            return a == b
        case (.string(let a), .string(let b)):
            // JSON string equality is by exact code points, not by Unicode
            // canonical equivalence (Swift's `==` treats "ä" and "a\u{308}"
            // as equal; JSON does not).
            return a.utf8.elementsEqual(b.utf8)
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return false }
            for i in a.indices where a[i] != b[i] { return false }
            return true
        case (.object(let a), .object(let b)):
            // JSON object equality is by key/value pairs, independent of
            // property order. Keys compare by exact code points; a repeated
            // key counts once, with its last value, so `==` stays reflexive.
            let left = lastWins(a)
            let right = lastWins(b)
            guard left.count == right.count else { return false }
            for (key, value) in left {
                guard let other = right[key] else { return false }
                if value != other { return false }
            }
            return true
        default:
            return false
        }
    }
}

/// The entries of an object keyed by exact code points; the last of a
/// repeated key wins.
private func lastWins(_ entries: [(String, JSONValue)]) -> [ScalarKey: JSONValue] {
    var index: [ScalarKey: JSONValue] = [:]
    index.reserveCapacity(entries.count)
    for (key, value) in entries { index[ScalarKey(key)] = value }
    return index
}

extension JSONValue: Hashable {
    /// Consistent with `==`: object hashing ignores key order, numbers hash by
    /// exact value, strings by code points.
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .null: hasher.combine(0)
        case .bool(let b): hasher.combine(1); hasher.combine(b)
        case .number(let n): hasher.combine(2); hasher.combine(n)
        case .string(let s): hasher.combine(3); hasher.combine(ScalarKey(s))
        case .array(let a):
            hasher.combine(4)
            hasher.combine(a.count)
            for e in a { hasher.combine(e) }
        case .object(let entries):
            hasher.combine(5)
            let distinct = lastWins(entries)
            hasher.combine(distinct.count)
            var sum = 0
            for (k, v) in distinct {
                var h = Hasher()
                h.combine(k)
                h.combine(v)
                sum = sum &+ h.finalize()
            }
            hasher.combine(sum)
        }
    }
}
