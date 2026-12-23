import Foundation

/// Translates ECMA-262 regular expressions, which JSON Schema uses, to the
/// ICU syntax of `NSRegularExpression`.
///
/// The two share most of their syntax but give some of it another meaning.
/// For example, ICU's `$` also matches before a final line break, its `\d`
/// and `\w` match digits and letters of every script, and `[` opens a nested
/// set inside a character class. The translation spells those out, and
/// refuses the ICU syntax that ECMA-262 does not have.
struct ECMAPattern {
    private let input: [Unicode.Scalar]
    private var index = 0
    private var output = String.UnicodeScalarView()

    /// `pattern` in ICU syntax, or nil when it is not valid ECMA-262.
    /// Structural errors, such as an unclosed group, are left for ICU to
    /// report.
    static func translate(_ pattern: String) -> String? {
        // `NSRegularExpression` refuses an empty pattern, which matches everything.
        if pattern.isEmpty { return "(?:)" }
        var translation = ECMAPattern(input: Array(pattern.unicodeScalars))
        guard translation.run() else { return nil }
        return String(translation.output)
    }

    private init(input: [Unicode.Scalar]) {
        self.input = input
    }

    // MARK: Class contents, written inside or outside brackets

    private static let digits = "0-9"
    private static let word = "A-Za-z0-9_"
    /// WhiteSpace and LineTerminator of ECMA-262.
    private static let space = "\\t\\n\\x{0B}\\f\\r \\x{A0}\\x{1680}\\x{2000}-\\x{200A}\\x{2028}\\x{2029}\\x{202F}\\x{205F}\\x{3000}\\x{FEFF}"

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        index + offset < input.count ? input[index + offset] : nil
    }

    private mutating func emit(_ text: String) {
        output.append(contentsOf: text.unicodeScalars)
    }

    private mutating func run() -> Bool {
        while let c = peek() {
            switch c {
            case "\\":
                guard escape(inClass: false) else { return false }
            case "[":
                guard characterClass() else { return false }
            case "$":
                emit("\\z")
                index += 1
            case "^":
                emit("\\A")
                index += 1
            case ".":
                emit("[^\\n\\r\\x{2028}\\x{2029}]")
                index += 1
            case "(":
                guard openGroup() else { return false }
            case "*", "+", "?":
                output.append(c)
                index += 1
                guard finishQuantifier() else { return false }
            case "{":
                let length = quantifierLength()
                if length == 0 {
                    // Not a quantifier, so the brace stands for itself.
                    emit("\\{")
                    index += 1
                    continue
                }
                output.append(contentsOf: input[index..<index + length])
                index += length
                guard finishQuantifier() else { return false }
            case "}":
                emit("\\}")
                index += 1
            default:
                output.append(c)
                index += 1
            }
        }
        return true
    }

    /// `?` makes a quantifier lazy. A second quantifier would be possessive
    /// or an error in ICU, and is an error in ECMA-262.
    private mutating func finishQuantifier() -> Bool {
        if peek() == "?" {
            output.append("?")
            index += 1
        }
        guard let next = peek() else { return true }
        return next != "+" && next != "*" && next != "?" && (next != "{" || quantifierLength() == 0)
    }

    /// The length of the `{n}`, `{n,}` or `{n,m}` at the current position,
    /// or 0 when the brace starts none.
    private func quantifierLength() -> Int {
        var i = index + 1
        func skipDigits() {
            while i < input.count, isDigit(input[i]) { i += 1 }
        }
        skipDigits()
        guard i > index + 1 else { return 0 }
        if i < input.count, input[i] == "," {
            i += 1
            skipDigits()
        }
        return i < input.count && input[i] == "}" ? i + 1 - index : 0
    }

    /// `(`, `(?:`, `(?=`, `(?!`, `(?<=`, `(?<!` and `(?<name>`. ICU also has
    /// comments, flags, and atomic and conditional groups.
    private mutating func openGroup() -> Bool {
        output.append("(")
        index += 1
        guard peek() == "?" else { return true }
        guard let kind = peek(1) else { return false }
        switch kind {
        case ":", "=", "!":
            emit("?")
            output.append(kind)
            index += 2
            return true
        case "<":
            if let next = peek(2), next == "=" || next == "!" {
                emit("?<")
                output.append(next)
                index += 3
                return true
            }
            index += 2
            guard let name = groupName() else { return false }
            emit("?<\(name)>")
            return true
        default:
            return false
        }
    }

    /// Reads `name>`. ICU allows only ASCII letters and digits in a name, so
    /// `$`, `_` and other letters are spelled out.
    private mutating func groupName() -> String? {
        var name = ""
        while let c = peek(), c != ">" {
            guard c == "$" || c == "_" || c.properties.isIDContinue else { return nil }
            if c.isASCII && c != "$" && c != "_" {
                name.unicodeScalars.append(c)
            } else {
                name += "x\(String(c.value, radix: 16))x"
            }
            index += 1
        }
        guard peek() == ">", !name.isEmpty, let first = name.unicodeScalars.first, !isDigit(first) else { return nil }
        index += 1
        return name
    }

    // MARK: Character classes

    private mutating func characterClass() -> Bool {
        index += 1
        let isNegated = peek() == "^"
        if isNegated { index += 1 }
        if peek() == "]" {
            // `[]` matches nothing and `[^]` matches anything.
            index += 1
            emit(isNegated ? "[\\s\\S]" : "(?!)")
            return true
        }
        emit(isNegated ? "[^" : "[")
        while let c = peek() {
            switch c {
            case "]":
                output.append("]")
                index += 1
                return true
            case "\\":
                guard escape(inClass: true) else { return false }
            case "[", "&", "~", "|", " ", "#", "^", "{", "}", "$", ":":
                // Plain characters here, but (some) ICU set syntax.
                output.append("\\")
                output.append(c)
                index += 1
            case "-":
                // Between two characters it makes a range; at either end, and
                // next to an escape such as `\d`, it is a plain hyphen.
                if isRangeHyphen() { output.append("-") } else { emit("\\-") }
                index += 1
            default:
                output.append(c)
                index += 1
            }
        }
        return false
    }

    /// Whether the hyphen at the current position joins two characters.
    private func isRangeHyphen() -> Bool {
        guard let previous = index > 0 ? input[index - 1] : nil, let next = peek(1), next != "]" else { return false }
        if previous == "[" || (previous == "^" && index > 1 && input[index - 2] == "[") {
            // First in the class, unless that `[` or `^` is itself a member.
            var start = index - 1
            while start > 0, input[start] == "^" || input[start] == "[" { start -= 1 }
            if index - start <= 3 { return false }
        }
        func isSetEscape(_ letter: Unicode.Scalar?) -> Bool {
            guard let letter else { return false }
            return "dDwWsSpP".unicodeScalars.contains(letter)
        }
        if next == "\\", isSetEscape(peek(2)) { return false }
        if index > 1, input[index - 2] == "\\", isSetEscape(previous) { return false }
        if previous == "}", let open = input[..<index].lastIndex(of: "{"), open > 1,
           input[open - 2] == "\\", "pP".unicodeScalars.contains(input[open - 1]) { return false }
        return true
    }

    // MARK: Escapes

    private mutating func escape(inClass: Bool) -> Bool {
        guard let c = peek(1) else { return false }
        index += 2
        switch c {
        case "d": emit(inClass ? Self.digits : "[\(Self.digits)]")
        case "D": emit("[^\(Self.digits)]")
        case "w": emit(inClass ? Self.word : "[\(Self.word)]")
        case "W": emit("[^\(Self.word)]")
        case "s": emit(inClass ? Self.space : "[\(Self.space)]")
        case "S": emit("[^\(Self.space)]")
        case "b":
            // ICU's own `\b` follows the letters of every script.
            emit(inClass ? "\\x{08}" : "(?:(?<=[\(Self.word)])(?![\(Self.word)])|(?<![\(Self.word)])(?=[\(Self.word)]))")
        case "B":
            if inClass { return false }
            emit("(?:(?<=[\(Self.word)])(?=[\(Self.word)])|(?<![\(Self.word)])(?![\(Self.word)]))")
        case "t", "n", "r", "f": emit("\\"); output.append(c)
        case "v": emit("\\x{0B}")
        case "0":
            if let next = peek(), isDigit(next) { return false }
            emit("\\x{00}")
        case "1"..."9":
            if inClass { return false }
            emit("\\")
            output.append(c)
            while let next = peek(), isDigit(next) {
                output.append(next)
                index += 1
            }
        case "c":
            guard let letter = peek(), letter.isASCII, letter.properties.isAlphabetic else { return false }
            index += 1
            emitScalar(letter.value % 32)
        case "x":
            guard let value = hex(digits: 2) else { return false }
            emitScalar(value)
        case "u": return unicodeEscape()
        case "p", "P": return property(negated: c == "P")
        case "k":
            if inClass || peek() != "<" { return false }
            index += 1
            guard let name = groupName() else { return false }
            emit("\\k<\(name)>")
        case "-", "/", "^", "$", "\\", ".", "*", "+", "?", "(", ")", "[", "]", "{", "}", "|":
            emit("\\")
            output.append(c)
        default:
            // Other punctuation is not a valid escape in ECMA-262's Unicode
            // mode, but it is harmless and common in schemas. An escaped
            // letter would be an unknown escape, or one that only ICU has.
            guard c.isASCII, !c.properties.isAlphabetic, !isDigit(c), c.value > 0x20 else { return false }
            emit("\\")
            output.append(c)
        }
        return true
    }

    private mutating func emitScalar(_ value: UInt32) {
        emit("\\x{\(String(value, radix: 16))}")
    }

    /// Reads exactly `digits` hex digits.
    private mutating func hex(digits: Int) -> UInt32? {
        var value: UInt32 = 0
        for offset in 0..<digits {
            guard let c = peek(offset), c.isASCII, let digit = Character(c).hexDigitValue else { return nil }
            value = value << 4 | UInt32(digit)
        }
        index += digits
        return value
    }

    /// `\uXXXX`, a surrogate pair of them, or `\u{X...}`.
    private mutating func unicodeEscape() -> Bool {
        if peek() == "{" {
            index += 1
            var value: UInt32 = 0
            var count = 0
            while let c = peek(), c != "}" {
                guard c.isASCII, let digit = Character(c).hexDigitValue, value <= 0x10FFFF else { return false }
                value = value << 4 | UInt32(digit)
                count += 1
                index += 1
            }
            guard peek() == "}", count > 0, value <= 0x10FFFF else { return false }
            index += 1
            emitScalar(value)
            return true
        }
        guard var value = hex(digits: 4) else { return false }
        if (0xD800...0xDBFF).contains(value), peek() == "\\", peek(1) == "u" {
            let saved = index
            index += 2
            if let low = hex(digits: 4), (0xDC00...0xDFFF).contains(low) {
                value = 0x10000 + (value - 0xD800) << 10 + (low - 0xDC00)
            } else {
                index = saved
            }
        }
        emitScalar(value)
        return true
    }

    /// `\p{...}`: the names of ECMA-262 are also ICU's.
    private mutating func property(negated: Bool) -> Bool {
        guard peek() == "{" else { return false }
        var name = ""
        var i = 1
        while let c = peek(i), c != "}" {
            guard c.isASCII, c.properties.isAlphabetic || isDigit(c) || c == "_" || c == "=" else { return false }
            name.unicodeScalars.append(c)
            i += 1
        }
        guard peek(i) == "}", !name.isEmpty else { return false }
        index += i + 1
        emit("\\\(negated ? "P" : "p"){\(name)}")
        return true
    }

    private func isDigit(_ c: Unicode.Scalar) -> Bool { c >= "0" && c <= "9" }
}
