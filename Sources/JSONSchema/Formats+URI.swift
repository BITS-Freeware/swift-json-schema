/// URIs, IRIs and URI templates.
extension Formats {
    /// An absolute URI (RFC 3986), or an IRI (RFC 3987) with `unicode`.
    static func isURI(_ s: String, unicode: Bool) -> Bool {
        URIReference(s).scheme != nil && isURIReference(s, unicode: unicode)
    }

    static func isURIReference(_ s: String, unicode: Bool) -> Bool {
        let uri = URIReference(s)
        // Without a scheme or an authority, a colon in the first segment
        // would read as the end of a scheme.
        if uri.scheme == nil, uri.authority == nil, uri.path.prefix(while: { $0 != "/" }).contains(":") { return false }
        if let authority = uri.authority, !isAuthority(authority, unicode: unicode) { return false }
        return hasOnly(uri.path, ":@/", unicode: unicode)
            && hasOnly(uri.query ?? "", ":@/?", unicode: unicode, allowPrivateUse: true)
            && hasOnly(uri.fragment ?? "", ":@/?", unicode: unicode)
    }

    private static func isAuthority(_ authority: String, unicode: Bool) -> Bool {
        var host = Substring(authority)
        if let at = host.firstIndex(of: "@") {
            guard hasOnly(String(host[..<at]), ":", unicode: unicode) else { return false }
            host = host[host.index(after: at)...]
        }
        if host.hasPrefix("[") {
            guard let close = host.firstIndex(of: "]") else { return false }
            let port = host[host.index(after: close)...]
            guard port.isEmpty || port.hasPrefix(":"), port.utf8.dropFirst().allSatisfy(isDigit) else { return false }
            return isIPLiteral(String(host[host.index(after: host.startIndex)..<close]))
        }
        if let colon = host.firstIndex(of: ":") {
            guard host[host.index(after: colon)...].utf8.allSatisfy(isDigit) else { return false }
            host = host[..<colon]
        }
        return hasOnly(String(host), "", unicode: unicode)
    }

    /// The inside of `[...]`: an IPv6 address, or `v` and a version.
    private static func isIPLiteral(_ s: String) -> Bool {
        guard s.hasPrefix("v") || s.hasPrefix("V") else { return isIpv6(s) }
        let parts = s.dropFirst().split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[0].utf8.allSatisfy(isHexDigit)
            && !parts[1].isEmpty && !parts[1].contains("%") && hasOnly(String(parts[1]), ":", unicode: false)
    }

    /// Whether `s` holds only unreserved characters, sub-delimiters, percent
    /// escapes and the characters in `extra`.
    private static func hasOnly(_ s: String, _ extra: String, unicode: Bool, allowPrivateUse: Bool = false) -> Bool {
        let c = Array(s.unicodeScalars)
        var i = 0
        while i < c.count {
            if c[i] == "%" {
                guard isPercentEscape(c, i) else { return false }
                i += 3
                continue
            }
            if c[i].isASCII {
                let byte = UInt8(c[i].value)
                guard isLetter(byte) || isDigit(byte) || "-._~!$&'()*+,;=".utf8.contains(byte)
                    || extra.utf8.contains(byte) else { return false }
            } else {
                guard unicode, isUCSChar(c[i]) || (allowPrivateUse && c[i].properties.generalCategory == .privateUse) else {
                    return false
                }
            }
            i += 1
        }
        return true
    }

    private static func isPercentEscape(_ c: [Unicode.Scalar], _ i: Int) -> Bool {
        i + 2 < c.count && c[i + 1].isASCII && c[i + 2].isASCII
            && isHexDigit(UInt8(c[i + 1].value)) && isHexDigit(UInt8(c[i + 2].value))
    }

    /// `ucschar` of RFC 3987.
    private static func isUCSChar(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0xA0...0xD7FF, 0xF900...0xFDCF, 0xFDF0...0xFFEF: return true
        case 0x10000...0xEFFFD: return c.value & 0xFFFF <= 0xFFFD && !(0xE0000...0xE0FFF).contains(c.value)
        default: return false
        }
    }

    // MARK: URI templates (RFC 6570)

    static func isURITemplate(_ s: String) -> Bool {
        let c = Array(s.unicodeScalars)
        var i = 0
        while i < c.count {
            switch c[i] {
            case "{":
                guard let close = c[i...].firstIndex(of: "}"), isTemplateExpression(c[(i + 1)..<close]) else { return false }
                i = close + 1
            case "%":
                guard isPercentEscape(c, i) else { return false }
                i += 3
            case "}", " ", "\"", "<", ">", "\\", "^", "`", "|", "\u{7F}":
                return false
            default:
                if c[i].value < 0x20 { return false }
                i += 1
            }
        }
        return true
    }

    private static func isTemplateExpression(_ expression: ArraySlice<Unicode.Scalar>) -> Bool {
        var variables = expression
        if let first = variables.first, "+#./;?&".unicodeScalars.contains(first) { variables.removeFirst() }
        return variables.split(separator: ",", omittingEmptySubsequences: false).allSatisfy { variable in
            var name = variable
            if name.last == "*" {
                name.removeLast()
            } else if let colon = name.firstIndex(of: ":") {
                let length = name[(colon + 1)...]
                guard (1...4).contains(length.count), length.first != "0",
                      length.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return false }
                name = name[..<colon]
            }
            return name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy(isTemplateName)
        }
    }

    private static func isTemplateName(_ part: ArraySlice<Unicode.Scalar>) -> Bool {
        let c = Array(part)
        var i = 0
        while i < c.count {
            if c[i] == "%" {
                guard isPercentEscape(c, i) else { return false }
                i += 3
            } else {
                guard c[i].isASCII, isLetter(UInt8(c[i].value)) || isDigit(UInt8(c[i].value)) || c[i] == "_" else { return false }
                i += 1
            }
        }
        return !c.isEmpty
    }
}
