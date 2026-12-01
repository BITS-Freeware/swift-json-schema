/// A JSON number that remembers the exact text it was parsed from.
///
/// Comparisons and arithmetic use `Double`, which is what the JSON Schema
/// numeric keywords need; the original text is kept so precision is never
/// silently lost when a value is serialized again. Equality is by value:
/// `1` and `1.0` are the same number.
public struct JSONNumber: Equatable, Sendable, CustomStringConvertible {
    /// The number's text exactly as it appeared in the document.
    public let text: String
    /// The number as a `Double`.
    public let double: Double

    public init(text: String, double: Double) {
        self.text = text
        self.double = double
    }

    public static func == (lhs: JSONNumber, rhs: JSONNumber) -> Bool {
        lhs.double == rhs.double
    }

    /// A number from a `Double`.
    public init(_ double: Double) {
        self.init(text: JSONNumber.canonicalText(for: double), double: double)
    }

    /// A number from an `Int`.
    public init(_ int: Int) {
        self.init(text: String(int), double: Double(int))
    }

    public var description: String { text }

    /// Whether this number is an integer value (no fractional part).
    public var isInteger: Bool {
        double.truncatingRemainder(dividingBy: 1) == 0 && double.isFinite
    }

    static func canonicalText(for double: Double) -> String {
        if double.isNaN || double.isInfinite {
            return "null"
        }
        if double.truncatingRemainder(dividingBy: 1) == 0 && abs(double) < 1e15 {
            return String(Int64(double))
        }
        return String(double)
    }
}
