/// Serializes a `JSONValue` back to JSON text.
public enum JSONSerializer {
    /// Serializes `value` to JSON text.
    ///
    /// - Parameters:
    ///   - value: The value to serialize.
    ///   - pretty: Whether to indent the output.
    public static func serialize(_ value: JSONValue, pretty: Bool = false) -> String {
        var out = ""
        write(value, into: &out, indent: 0, pretty: pretty)
        return out
    }

    private static func write(_ value: JSONValue, into out: inout String, indent: Int, pretty: Bool) {
        switch value {
        case .null:
            out += "null"
        case .bool(let b):
            out += b ? "true" : "false"
        case .number(let n):
            out += n.text
        case .string(let s):
            writeString(s, into: &out)
        case .array(let elements):
            if elements.isEmpty {
                out += "[]"
                return
            }
            out += "["
            for (i, element) in elements.enumerated() {
                if i > 0 { out += "," }
                if pretty {
                    out += "\n"
                    out += String(repeating: "  ", count: indent + 1)
                }
                write(element, into: &out, indent: indent + 1, pretty: pretty)
            }
            if pretty {
                out += "\n"
                out += String(repeating: "  ", count: indent)
            }
            out += "]"
        case .object(let entries):
            if entries.isEmpty {
                out += "{}"
                return
            }
            out += "{"
            for (i, entry) in entries.enumerated() {
                if i > 0 { out += "," }
                if pretty {
                    out += "\n"
                    out += String(repeating: "  ", count: indent + 1)
                }
                writeString(entry.0, into: &out)
                out += ":"
                if pretty { out += " " }
                write(entry.1, into: &out, indent: indent + 1, pretty: pretty)
            }
            if pretty {
                out += "\n"
                out += String(repeating: "  ", count: indent)
            }
            out += "}"
        }
    }

    private static func writeString(_ s: String, into out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }
}

public extension JSONValue {
    /// Serializes this value to JSON text.
    func toJSONString(pretty: Bool = false) -> String {
        JSONSerializer.serialize(self, pretty: pretty)
    }
}
