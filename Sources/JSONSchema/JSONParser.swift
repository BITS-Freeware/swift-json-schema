import Foundation

/// Errors thrown while parsing JSON.
public struct JSONParseError: Error, CustomStringConvertible, Sendable, Equatable {
    public let message: String
    public let line: Int
    public let column: Int

    public var description: String {
        "\(message) (line \(line), column \(column))"
    }
}

/// A JSON parser that keeps number text and object key order.
///
/// The parser iterates Unicode scalars (code points), not grapheme clusters:
/// JSON is defined in terms of code points, and a combining mark next to a
/// structural character (e.g. `"` + U+302E) would otherwise merge into one
/// grapheme cluster and desynchronize the parser.
public struct JSONParser: Sendable {
    /// The deepest array/object nesting accepted; deeper input throws a
    /// `JSONParseError` instead of overflowing the stack.
    public let maxDepth: Int

    public init(maxDepth: Int = 512) {
        self.maxDepth = maxDepth
    }

    /// Parses a single JSON value from `text`.
    public func parse(_ text: String) throws -> JSONValue {
        var scanner = Scanner(text: text, maxDepth: maxDepth)
        let value = try scanner.parseValue()
        scanner.skipWhitespace()
        guard scanner.isAtEnd else {
            throw scanner.error("unexpected trailing characters")
        }
        return value
    }

    private struct Scanner {
        let text: String
        let scalars: [Unicode.Scalar]
        var index: Int = 0
        var depth = 0
        let maxDepth: Int

        init(text: String, maxDepth: Int) {
            self.maxDepth = maxDepth
            self.text = text
            self.scalars = Array(text.unicodeScalars)
        }

        var isAtEnd: Bool { index >= scalars.count }

        /// True for ASCII digits 0-9.
        func isDigit(_ s: Unicode.Scalar) -> Bool {
            s.value >= 0x30 && s.value <= 0x39
        }

        /// True for ASCII digits 1-9.
        func isNonZeroDigit(_ s: Unicode.Scalar) -> Bool {
            s.value >= 0x31 && s.value <= 0x39
        }

        func position() -> (line: Int, column: Int) {
            var line = 1
            var column = 1
            var i = 0
            while i < index {
                if scalars[i] == "\n" {
                    line += 1
                    column = 1
                } else {
                    column += 1
                }
                i += 1
            }
            return (line, column)
        }

        func error(_ message: String) -> JSONParseError {
            let pos = position()
            return JSONParseError(message: message, line: pos.line, column: pos.column)
        }

        mutating func skipWhitespace() {
            while !isAtEnd {
                let c = scalars[index]
                if c == " " || c == "\t" || c == "\n" || c == "\r" {
                    index += 1
                } else {
                    break
                }
            }
        }

        mutating func parseValue() throws -> JSONValue {
            skipWhitespace()
            guard !isAtEnd else { throw error("unexpected end of input") }
            switch scalars[index] {
            case "{", "[":
                depth += 1
                defer { depth -= 1 }
                guard depth <= maxDepth else { throw error("nesting deeper than \(maxDepth) levels") }
                return scalars[index] == "{" ? try parseObject() : try parseArray()
            case "\"": return .string(try parseString())
            case "t": return try parseLiteral("true") { .bool(true) }
            case "f": return try parseLiteral("false") { .bool(false) }
            case "n": return try parseLiteral("null") { .null }
            default:
                return try parseNumber()
            }
        }

        mutating func parseLiteral(_ literal: String, _ value: @escaping () -> JSONValue) throws -> JSONValue {
            for c in literal.unicodeScalars {
                if isAtEnd || scalars[index] != c {
                    throw error("invalid literal")
                }
                index += 1
            }
            return value()
        }

        mutating func parseObject() throws -> JSONValue {
            index += 1 // consume "{"
            var entries: [(String, JSONValue)] = []
            skipWhitespace()
            if !isAtEnd && scalars[index] == "}" {
                index += 1
                return .object(entries)
            }
            while true {
                skipWhitespace()
                guard !isAtEnd else { throw error("unterminated object") }
                guard scalars[index] == "\"" else { throw error("expected string key") }
                let key = try parseString()
                skipWhitespace()
                guard !isAtEnd, scalars[index] == ":" else { throw error("expected ':'") }
                index += 1
                let value = try parseValue()
                entries.append((key, value))
                skipWhitespace()
                guard !isAtEnd else { throw error("unterminated object") }
                if scalars[index] == "," {
                    index += 1
                } else if scalars[index] == "}" {
                    index += 1
                    return .object(entries)
                } else {
                    throw error("expected ',' or '}' in object")
                }
            }
        }

        mutating func parseArray() throws -> JSONValue {
            index += 1 // consume "["
            var elements: [JSONValue] = []
            skipWhitespace()
            if !isAtEnd && scalars[index] == "]" {
                index += 1
                return .array(elements)
            }
            while true {
                let value = try parseValue()
                elements.append(value)
                skipWhitespace()
                guard !isAtEnd else { throw error("unterminated array") }
                if scalars[index] == "," {
                    index += 1
                } else if scalars[index] == "]" {
                    index += 1
                    return .array(elements)
                } else {
                    throw error("expected ',' or ']' in array")
                }
            }
        }

        mutating func parseString() throws -> String {
            index += 1 // consume opening quote
            var result = ""
            while true {
                if isAtEnd { throw error("unterminated string") }
                let c = scalars[index]
                if c == "\"" {
                    index += 1
                    return result
                } else if c == "\\" {
                    index += 1
                    if isAtEnd { throw error("unterminated escape") }
                    let escape = scalars[index]
                    switch escape {
                    case "\"": result.unicodeScalars.append("\"")
                    case "\\": result.unicodeScalars.append("\\")
                    case "/": result.unicodeScalars.append("/")
                    case "b": result.unicodeScalars.append("\u{08}")
                    case "f": result.unicodeScalars.append("\u{0C}")
                    case "n": result.unicodeScalars.append("\n")
                    case "r": result.unicodeScalars.append("\r")
                    case "t": result.unicodeScalars.append("\t")
                    case "u":
                        index += 1
                        guard index + 4 <= scalars.count else {
                            throw error("truncated unicode escape")
                        }
                        guard let code = hexValue(at: index) else {
                            throw error("invalid unicode escape")
                        }
                        index += 4
                        // Handle surrogate pairs; a lone surrogate is an error.
                        if (0xD800...0xDBFF).contains(code) {
                            if index + 6 <= scalars.count
                                && scalars[index] == "\\"
                                && scalars[index + 1] == "u" {
                                if let low = hexValue(at: index + 2),
                                   (0xDC00...0xDFFF).contains(low) {
                                    let scalar = 0x10000
                                        + ((code - 0xD800) << 10)
                                        + (low - 0xDC00)
                                    if let scalarValue = Unicode.Scalar(scalar) {
                                        result.unicodeScalars.append(scalarValue)
                                        index += 6
                                        continue
                                    }
                                }
                            }
                            throw error("unpaired high surrogate in unicode escape")
                        }
                        guard let scalar = Unicode.Scalar(code) else {
                            throw error("unpaired low surrogate in unicode escape")
                        }
                        result.unicodeScalars.append(scalar)
                        // index already points past the 4 hex digits.
                        continue
                    default:
                        throw error("invalid escape character")
                    }
                    index += 1
                } else if c.value < 0x20 {
                    throw error("unescaped control character in string")
                } else {
                    result.unicodeScalars.append(c)
                    index += 1
                }
            }
        }

        /// The value of the four hex digits at `start`, or nil. `UInt32`'s own
        /// parser would also accept a sign.
        func hexValue(at start: Int) -> UInt32? {
            var value: UInt32 = 0
            for scalar in scalars[start..<start + 4] {
                switch scalar.value {
                case 0x30...0x39: value = value << 4 | (scalar.value - 0x30)
                case 0x41...0x46: value = value << 4 | (scalar.value - 0x37)
                case 0x61...0x66: value = value << 4 | (scalar.value - 0x57)
                default: return nil
                }
            }
            return value
        }

        mutating func parseNumber() throws -> JSONValue {
            let start = index
            if !isAtEnd && scalars[index] == "-" {
                index += 1
            }
            // Integer part.
            if isAtEnd { throw error("invalid number") }
            if scalars[index] == "0" {
                index += 1
            } else if isNonZeroDigit(scalars[index]) {
                while !isAtEnd && isDigit(scalars[index]) {
                    index += 1
                }
            } else {
                throw error("invalid number")
            }
            // Fractional part.
            if !isAtEnd && scalars[index] == "." {
                index += 1
                guard !isAtEnd, isDigit(scalars[index]) else {
                    throw error("invalid number fraction")
                }
                while !isAtEnd && isDigit(scalars[index]) {
                    index += 1
                }
            }
            // Exponent part.
            if !isAtEnd && (scalars[index] == "e" || scalars[index] == "E") {
                index += 1
                if !isAtEnd && (scalars[index] == "+" || scalars[index] == "-") {
                    index += 1
                }
                guard !isAtEnd, isDigit(scalars[index]) else {
                    throw error("invalid number exponent")
                }
                while !isAtEnd && isDigit(scalars[index]) {
                    index += 1
                }
            }
            let text = String(scalars[start..<index].map { Character($0) })
            guard let double = Double(text) else {
                throw error("invalid number")
            }
            return .number(JSONNumber(text: text, double: double))
        }
    }
}

public extension JSONValue {
    /// Parses `text` as a single JSON value, rejecting nesting deeper than
    /// `maxDepth`.
    static func parse(_ text: String, maxDepth: Int = 512) throws -> JSONValue {
        try JSONParser(maxDepth: maxDepth).parse(text)
    }
}
