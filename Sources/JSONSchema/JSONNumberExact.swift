/// Exact decimal comparison for `JSONNumber`.
///
/// A number's text is reduced to `digits x 10^exponent` with no leading or
/// trailing zeros in `digits`, so `1`, `1.0` and `1e0` are equal and integers
/// beyond 2^53 are told apart exactly.
struct DecimalParts: Hashable {
    var negative: Bool
    /// Decimal digits (0-9), most significant first; empty for zero.
    var digits: [UInt8]
    var exponent: Int

    var isZero: Bool { digits.isEmpty }

    /// Parses JSON number text. Nil when it is not valid number text or its
    /// exponent is too large to track.
    init?(text: String) {
        var negative = false
        var digits: [UInt8] = []
        var fractionDigits = 0
        var seenDot = false
        var exponentValue = 0
        var exponentNegative = false
        var exponentDigits = 0
        var inExponent = false
        var sawDigit = false
        for b in text.utf8 {
            if inExponent {
                switch b {
                case 0x2B where exponentDigits == 0: continue
                case 0x2D where exponentDigits == 0: exponentNegative = true
                case 0x30...0x39:
                    exponentDigits += 1
                    guard exponentDigits <= 9 else { return nil }
                    exponentValue = exponentValue * 10 + Int(b - 0x30)
                default: return nil
                }
                continue
            }
            switch b {
            case 0x2D where digits.isEmpty && !sawDigit && !negative: negative = true
            case 0x30...0x39:
                sawDigit = true
                digits.append(b - 0x30)
                if seenDot { fractionDigits += 1 }
            case 0x2E where !seenDot && sawDigit: seenDot = true
            case 0x65 where sawDigit, 0x45 where sawDigit: inExponent = true
            default: return nil
            }
        }
        guard sawDigit, !inExponent || exponentDigits > 0 else { return nil }
        var exponent = (exponentNegative ? -exponentValue : exponentValue) - fractionDigits
        var start = 0
        while start < digits.count, digits[start] == 0 { start += 1 }
        var end = digits.count
        while end > start, digits[end - 1] == 0 {
            end -= 1
            exponent += 1
        }
        self.digits = Array(digits[start..<end])
        self.negative = negative && !self.digits.isEmpty
        self.exponent = self.digits.isEmpty ? 0 : exponent
    }

    /// -1, 0 or 1.
    func compare(_ other: DecimalParts) -> Int {
        if isZero && other.isZero { return 0 }
        if negative != other.negative { return negative ? -1 : 1 }
        let sign = negative ? -1 : 1
        if isZero { return -sign }
        if other.isZero { return sign }
        let magnitude = digits.count + exponent
        let otherMagnitude = other.digits.count + other.exponent
        if magnitude != otherMagnitude { return (magnitude < otherMagnitude ? -1 : 1) * sign }
        for i in 0..<min(digits.count, other.digits.count) where digits[i] != other.digits[i] {
            return (digits[i] < other.digits[i] ? -1 : 1) * sign
        }
        if digits.count == other.digits.count { return 0 }
        return (digits.count < other.digits.count ? -1 : 1) * sign
    }
}

extension JSONNumber {
    /// The exact decimal value, or nil for a non-finite number.
    var parts: DecimalParts? {
        if let p = DecimalParts(text: text) { return p }
        return double.isFinite ? DecimalParts(text: String(double)) : nil
    }

    /// The value as an `Int`, clamped to `Int.min...Int.max` (NaN is 0) and
    /// truncated toward zero. Never traps.
    public var clampedInt: Int {
        if double.isNaN { return 0 }
        if double >= 9.2233720368547758e18 { return Int.max }
        if double <= -9.2233720368547758e18 { return Int.min }
        return Int(double)
    }

    /// -1, 0 or 1; exact for integers beyond 2^53 and long decimals.
    func compared(to other: JSONNumber) -> Int {
        if double != other.double { return double < other.double ? -1 : 1 }
        if text == other.text { return 0 }
        if let a = parts, let b = other.parts { return a.compare(b) }
        return 0
    }

    /// Whether this number is an exact multiple of `divisor` (non-zero).
    /// Nil when the exact check is out of range, so the caller falls back to
    /// floating point.
    func isExactMultiple(of divisor: JSONNumber) -> Bool? {
        guard let a = parts, let b = divisor.parts, !b.isZero else { return nil }
        if a.isZero { return true }
        // a / b = (da / db) * 10^k with da and db free of trailing zeros.
        let k = a.exponent - b.exponent
        if k < 0 { return false }
        guard k <= 10_000, b.digits.count <= 18 else { return nil }
        var divisorValue: UInt64 = 0
        for d in b.digits { divisorValue = divisorValue * 10 + UInt64(d) }
        var remainder: UInt64 = 0
        for d in a.digits { remainder = (remainder * 10 + UInt64(d)) % divisorValue }
        for _ in 0..<k { remainder = (remainder * 10) % divisorValue }
        return remainder == 0
    }
}
