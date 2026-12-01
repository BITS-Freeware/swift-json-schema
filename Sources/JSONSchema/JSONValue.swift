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
        for entry in entries where entry.0 == key {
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
            return Array(a.unicodeScalars) == Array(b.unicodeScalars)
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return false }
            for i in a.indices where a[i] != b[i] { return false }
            return true
        case (.object(let a), .object(let b)):
            // JSON object equality is by key/value pairs, independent of
            // property order.
            guard a.count == b.count else { return false }
            for (key, value) in a {
                guard let other = b.first(where: { $0.0 == key }) else { return false }
                if value != other.1 { return false }
            }
            return true
        default:
            return false
        }
    }
}
