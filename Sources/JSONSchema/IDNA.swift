import Foundation

/// Internationalized host names: IDNA 2008 (RFC 5890 to RFC 5893).
///
/// Which code points are allowed is derived from Unicode properties, as
/// RFC 5892 does. The standard library has no joining types and no
/// bidirectional classes, so those come from ranges: joining types cover the
/// basic Arabic block, and bidirectional classes go by block.
enum IDNA {
    /// Whether `s` is a host name whose labels may be U-labels.
    static func isHostname(_ s: String) -> Bool {
        let labels = map(s).split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        var encodedLength = labels.count - 1
        var decoded: [[Unicode.Scalar]] = []
        for label in labels {
            if label.unicodeScalars.allSatisfy(\.isASCII) {
                guard Formats.isHostname(label), !hasReservedHyphens(label) || label.hasPrefix("xn--") else { return false }
                encodedLength += label.utf8.count
                let suffix = label.hasPrefix("xn--") ? Punycode.decode(String(label.dropFirst(4))) : nil
                decoded.append(suffix ?? Array(label.unicodeScalars))
            } else {
                guard isULabel(label), let encoded = Punycode.encode(Array(label.unicodeScalars)),
                      encoded.utf8.count + 4 <= 63 else { return false }
                encodedLength += encoded.utf8.count + 4
                decoded.append(Array(label.unicodeScalars))
            }
        }
        guard encodedLength <= 253 else { return false }
        // The bidi rule applies to every label once one is right-to-left.
        let isBidi = decoded.joined().contains { [.r, .al, .an].contains(bidiClass($0)) }
        return !isBidi || decoded.allSatisfy(satisfiesBidiRule)
    }

    /// Whether `label`, which starts with `xn--`, encodes a valid U-label.
    static func isALabel(_ label: String) -> Bool {
        let suffix = String(label.dropFirst(4)).lowercased()
        guard let scalars = Punycode.decode(suffix), !scalars.allSatisfy(\.isASCII) else { return false }
        var text = String.UnicodeScalarView()
        text.append(contentsOf: scalars)
        guard isULabel(String(text)), Punycode.encode(scalars) == suffix else { return false }
        return !scalars.contains { [.r, .al, .an].contains(bidiClass($0)) } || satisfiesBidiRule(scalars)
    }

    /// What a user may type, mapped to what the rules check: lower case,
    /// compatibility forms replaced, invisible characters removed, and the
    /// ideographic full stops as dots.
    private static func map(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for c in s.unicodeScalars {
            switch c.value {
            case 0x3002, 0xFF0E, 0xFF61: out.append(".")
            case 0xAD, 0x200B, 0x2060, 0xFEFF, 0xFE00...0xFE0F: continue
            default: out.append(contentsOf: c.properties.lowercaseMapping.unicodeScalars)
            }
        }
        return String(out).precomposedStringWithCompatibilityMapping
    }

    private static func hasReservedHyphens(_ label: String) -> Bool {
        label.dropFirst(2).hasPrefix("--")
    }

    private static func isULabel(_ label: String) -> Bool {
        let c = Array(label.unicodeScalars)
        guard let first = c.first, first != "-", c.last != "-", !hasReservedHyphens(label),
              ![.nonspacingMark, .spacingMark, .enclosingMark].contains(first.properties.generalCategory),
              label.precomposedStringWithCanonicalMapping.utf8.elementsEqual(label.utf8) else { return false }
        return c.indices.allSatisfy { isAllowed(c, at: $0) }
    }

    // MARK: Code points (RFC 5892)

    private static func isAllowed(_ label: [Unicode.Scalar], at i: Int) -> Bool {
        let c = label[i]
        func contains(_ range: ClosedRange<UInt32>) -> Bool { label.contains { range.contains($0.value) } }
        switch c.value {
        // Exceptions, section 2.6.
        case 0xDF, 0x3C2, 0x6FD, 0x6FE, 0xF0B, 0x3007: return true
        case 0x640, 0x7FA, 0x302E, 0x302F, 0x3031...0x3035, 0x303B: return false
        // Contextual rules, appendix A.
        case 0x200C: return follows(label, i, isVirama) || joins(label, at: i)
        case 0x200D: return follows(label, i, isVirama)
        case 0xB7: return follows(label, i) { $0 == "l" } && i + 1 < label.count && label[i + 1] == "l"
        case 0x375: return i + 1 < label.count && isGreek(label[i + 1])
        case 0x5F3, 0x5F4: return follows(label, i) { (0x591...0x5F4).contains($0.value) }
        case 0x30FB:
            return label.contains { $0 != c && ((0x3041...0x30FF).contains($0.value) || $0.properties.isIdeographic) }
        case 0x660...0x669: return !contains(0x6F0...0x6F9)
        case 0x6F0...0x6F9: return !contains(0x660...0x669)
        // Old Hangul Jamo, and blocks of symbols for combining.
        case 0x1100...0x11FF, 0xA960...0xA97F, 0xD7B0...0xD7FF: return false
        case 0x20D0...0x20FF, 0x1D100...0x1D24F: return false
        case 0x2D: return true
        default: break
        }
        let properties = c.properties
        if properties.isDefaultIgnorableCodePoint || properties.isWhitespace || properties.isNoncharacterCodePoint { return false }
        switch properties.generalCategory {
        case .lowercaseLetter, .otherLetter, .modifierLetter, .decimalNumber, .nonspacingMark, .spacingMark:
            // Not changed by case folding and compatibility mapping.
            return properties.lowercaseMapping.precomposedStringWithCompatibilityMapping.unicodeScalars.elementsEqual([c])
                || String(c).precomposedStringWithCanonicalMapping.unicodeScalars.elementsEqual([c]) && properties.canonicalCombiningClass != .notReordered
        default:
            return false
        }
    }

    private static func follows(_ label: [Unicode.Scalar], _ i: Int, _ test: (Unicode.Scalar) -> Bool) -> Bool {
        i > 0 && test(label[i - 1])
    }

    private static func isVirama(_ c: Unicode.Scalar) -> Bool { c.properties.canonicalCombiningClass == .virama }

    private static func isGreek(_ c: Unicode.Scalar) -> Bool {
        ((0x370...0x3FF).contains(c.value) || (0x1F00...0x1FFF).contains(c.value)) && c.properties.isAlphabetic
    }

    /// Whether the zero-width non-joiner at `i` separates two Arabic letters
    /// that would otherwise join.
    private static func joins(_ label: [Unicode.Scalar], at i: Int) -> Bool {
        func isTransparent(_ c: Unicode.Scalar) -> Bool { c.properties.generalCategory == .nonspacingMark }
        guard let before = label[..<i].last(where: { !isTransparent($0) }),
              let after = label[(i + 1)...].first(where: { !isTransparent($0) }) else { return false }
        return isArabicLetter(before) && !joinsOnlyBackwards(before) && isArabicLetter(after)
    }

    private static func isArabicLetter(_ c: Unicode.Scalar) -> Bool {
        (0x620...0x6FF).contains(c.value) && c.properties.isAlphabetic && c.value != 0x621 && c.value != 0x674
    }

    /// Right-joining letters, such as alef and dal.
    private static func joinsOnlyBackwards(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x622...0x625, 0x627, 0x629, 0x62F...0x632, 0x648, 0x671...0x673, 0x675...0x677, 0x688...0x699,
             0x6C0, 0x6C3...0x6CB, 0x6CD, 0x6CF, 0x6D2, 0x6D3, 0x6D5, 0x6EE, 0x6EF: return true
        default: return false
        }
    }

    // MARK: Right-to-left labels (RFC 5893)

    private enum BidiClass { case l, r, al, an, en, es, nsm, on }

    private static func bidiClass(_ c: Unicode.Scalar) -> BidiClass {
        switch c.value {
        case 0x30...0x39, 0x6F0...0x6F9: return .en
        case 0x2D: return .es
        case 0x600...0x605, 0x660...0x669, 0x66B, 0x66C, 0x6DD: return .an
        default: break
        }
        switch c.properties.generalCategory {
        case .nonspacingMark, .enclosingMark: return .nsm
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .spacingMark, .decimalNumber:
            break
        default:
            return (0x590...0x5FF).contains(c.value) ? .r : .on
        }
        switch c.value {
        case 0x590...0x5FF, 0x7C0...0x85F, 0xFB1D...0xFB4F, 0x10800...0x10FFF, 0x1E800...0x1EFFF: return .r
        case 0x600...0x7BF, 0x860...0x8FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: return .al
        default: return .l
        }
    }

    private static func satisfiesBidiRule(_ label: [Unicode.Scalar]) -> Bool {
        let classes = label.map(bidiClass)
        guard let first = classes.first, let last = classes.last(where: { $0 != .nsm }) else { return false }
        switch first {
        case .r, .al:
            return !classes.contains(.l) && [.r, .al, .en, .an].contains(last)
                && !(classes.contains(.en) && classes.contains(.an))
        case .l:
            return !classes.contains { [.r, .al, .an].contains($0) } && [.l, .en].contains(last)
        default:
            return false
        }
    }
}

/// The encoding of U-labels in ASCII (RFC 3492), without the `xn--` prefix.
enum Punycode {
    private static func adapt(_ delta: Int, _ points: Int, isFirst: Bool) -> Int {
        var delta = isFirst ? delta / 700 : delta / 2
        delta += delta / points
        var k = 0
        while delta > 455 {
            delta /= 35
            k += 36
        }
        return k + 36 * delta / (delta + 38)
    }

    private static func threshold(_ k: Int, _ bias: Int) -> Int { min(max(k - bias, 1), 26) }

    static func decode(_ s: String) -> [Unicode.Scalar]? {
        let bytes = Array(s.lowercased().utf8)
        guard bytes.allSatisfy({ $0 < 0x80 }) else { return nil }
        var output: [Unicode.Scalar] = []
        var i = 0
        if let delimiter = bytes.lastIndex(of: 0x2D) {
            output = bytes[..<delimiter].map { Unicode.Scalar($0) }
            i = delimiter + 1
        }
        var n = 0x80, position = 0, bias = 72, isFirst = true
        while i < bytes.count {
            let old = position
            var weight = 1, k = 36
            while true {
                guard i < bytes.count else { return nil }
                let digit: Int
                switch bytes[i] {
                case 0x61...0x7A: digit = Int(bytes[i]) - 0x61
                case 0x30...0x39: digit = Int(bytes[i]) - 0x30 + 26
                default: return nil
                }
                i += 1
                position += digit * weight
                guard position < 1 << 40 else { return nil }
                let t = threshold(k, bias)
                if digit < t { break }
                weight *= 36 - t
                k += 36
                guard weight < 1 << 40 else { return nil }
            }
            let count = output.count + 1
            bias = adapt(position - old, count, isFirst: isFirst)
            isFirst = false
            n += position / count
            position %= count
            guard n <= 0x10FFFF, let scalar = Unicode.Scalar(UInt32(n)) else { return nil }
            output.insert(scalar, at: position)
            position += 1
        }
        return output
    }

    static func encode(_ input: [Unicode.Scalar]) -> String? {
        // A longer label cannot fit in 63 octets, and encoding is quadratic.
        guard input.count <= 63 else { return nil }
        let basic = input.filter(\.isASCII)
        var output = basic.map { UInt8($0.value) }
        if !basic.isEmpty { output.append(0x2D) }
        var n = 0x80, delta = 0, bias = 72, handled = basic.count
        while handled < input.count {
            guard let next = input.lazy.map({ Int($0.value) }).filter({ $0 >= n }).min() else { return nil }
            delta += (next - n) * (handled + 1)
            n = next
            for c in input {
                if c.value < n { delta += 1 }
                guard c.value == n else { continue }
                var q = delta, k = 36
                while true {
                    let t = threshold(k, bias)
                    if q < t { break }
                    let digit = t + (q - t) % (36 - t)
                    output.append(UInt8(digit < 26 ? digit + 0x61 : digit - 26 + 0x30))
                    q = (q - t) / (36 - t)
                    k += 36
                }
                output.append(UInt8(q < 26 ? q + 0x61 : q - 26 + 0x30))
                bias = adapt(delta, handled + 1, isFirst: handled == basic.count)
                delta = 0
                handled += 1
            }
            delta += 1
            n += 1
        }
        return String(decoding: output, as: UTF8.self)
    }
}
