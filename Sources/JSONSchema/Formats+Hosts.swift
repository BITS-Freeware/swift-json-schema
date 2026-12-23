/// Email addresses, host names and IP addresses.
extension Formats {
    // MARK: Email (RFC 5321, and RFC 6531 with `unicode`)

    static func isEmail(_ s: String, unicode: Bool) -> Bool {
        guard let at = s.unicodeScalars.lastIndex(of: "@") else { return false }
        let domain = String(s[s.unicodeScalars.index(after: at)...])
        guard isLocalPart(Array(s.unicodeScalars[..<at]), unicode: unicode) else { return false }
        if domain.hasPrefix("[") {
            guard domain.hasSuffix("]") else { return false }
            let literal = String(domain.dropFirst().dropLast())
            if literal.lowercased().hasPrefix("ipv6:") { return isIpv6(String(literal.dropFirst(5))) }
            return isIpv4(literal)
        }
        return unicode ? IDNA.isHostname(domain) : isHostname(domain)
    }

    /// A dot-separated run of atoms, or a quoted string.
    private static func isLocalPart(_ s: [Unicode.Scalar], unicode: Bool) -> Bool {
        if s.first == "\"" {
            guard s.count >= 2, s.last == "\"" else { return false }
            var i = 1
            while i < s.count - 1 {
                if s[i] == "\\" {
                    i += 1
                    // The closing quote cannot be the escaped character.
                    guard i < s.count - 1, (0x20...0x7E).contains(s[i].value) else { return false }
                } else if s[i] == "\"" || !((0x20...0x7E).contains(s[i].value) || (unicode && !s[i].isASCII)) {
                    return false
                }
                i += 1
            }
            return true
        }
        return s.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { atom in
            !atom.isEmpty && atom.allSatisfy { c in
                guard c.isASCII else { return unicode }
                let byte = UInt8(c.value)
                return isLetter(byte) || isDigit(byte) || "!#$%&'*+-/=?^_`{|}~".utf8.contains(byte)
            }
        }
    }

    // MARK: Host names (RFC 1123, with the A-labels of RFC 5890)

    static func isHostname(_ s: String) -> Bool {
        guard s.utf8.count <= 253 else { return false }
        return s.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false).allSatisfy { label in
            guard (1...63).contains(label.count), label.first != UInt8(ascii: "-"), label.last != UInt8(ascii: "-"),
                  label.allSatisfy({ isLetter($0) || isDigit($0) || $0 == UInt8(ascii: "-") }) else { return false }
            let text = String(decoding: label, as: UTF8.self)
            return !text.lowercased().hasPrefix("xn--") || IDNA.isALabel(text)
        }
    }

    // MARK: IP addresses

    static func isIpv4(_ s: String) -> Bool {
        let parts = s.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { part in
            guard (1...3).contains(part.count), part.allSatisfy(isDigit) else { return false }
            if part.count > 1 && part.first == UInt8(ascii: "0") { return false }
            return part.reduce(0) { $0 * 10 + Int($1 - 0x30) } <= 255
        }
    }

    /// RFC 4291, section 2.2: eight groups, where one `::` stands for at
    /// least one group and an IPv4 address may stand for the last two.
    static func isIpv6(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        let colon = UInt8(ascii: ":")
        guard let gap = bytes.indices.dropLast().first(where: { bytes[$0] == colon && bytes[$0 + 1] == colon }) else {
            return groupCount(bytes[...], mayEndInIpv4: true) == 8
        }
        guard let left = groupCount(bytes[..<gap], mayEndInIpv4: false),
              let right = groupCount(bytes[(gap + 2)...], mayEndInIpv4: true) else { return false }
        return left + right < 8
    }

    /// The number of 16-bit groups in `s`, or nil when it is malformed.
    private static func groupCount(_ s: ArraySlice<UInt8>, mayEndInIpv4: Bool) -> Int? {
        if s.isEmpty { return 0 }
        let groups = s.split(separator: UInt8(ascii: ":"), omittingEmptySubsequences: false)
        var count = 0
        for (i, group) in groups.enumerated() {
            if (1...4).contains(group.count), group.allSatisfy(isHexDigit) {
                count += 1
            } else if mayEndInIpv4, i == groups.count - 1, isIpv4(String(decoding: group, as: UTF8.self)) {
                count += 2
            } else {
                return nil
            }
        }
        return count
    }
}
