/// The keywords that look at a value itself, not at subschemas.
extension Evaluation {
    func assertFormat(_ instance: JSONValue, _ schema: JSONValue, _ outcome: Outcome) {
        // `format` belongs to a vocabulary of its own, so it is checked even
        // when the validation vocabulary is not active.
        guard validateFormats, case .string(let format)? = schema["format"], case .string(let string) = instance else { return }
        if !Formats.matches(format, string) { outcome.fail("format", "does not match format '\(format)'") }
    }

    func assertScalars(_ instance: JSONValue, _ schema: JSONValue, _ outcome: Outcome) {
        if let type = schema["type"], !typeMatches(instance, type) {
            outcome.fail("type", "expected \(describe(type)), got \(typeName(instance))")
        }
        if let constant = schema["const"], instance != constant {
            outcome.fail("const", "must equal the const value")
        }
        if case .array(let options)? = schema["enum"], !options.contains(instance) {
            outcome.fail("enum", "must be one of the enum values")
        }
        if outcome.isDone { return }
        switch instance {
        case .number(let number): assertNumber(number, schema, outcome)
        case .string(let string): assertString(string, schema, outcome)
        case .array(let elements): assertArray(elements, schema, outcome)
        case .object(let entries): assertObject(entries, schema, outcome)
        case .null, .bool: break
        }
    }

    /// The value of a keyword that holds a count.
    private func count(_ keyword: String, _ schema: JSONValue) -> Int? {
        guard case .number(let n)? = schema[keyword] else { return nil }
        return n.clampedInt
    }

    private func assertObject(_ entries: [(String, JSONValue)], _ schema: JSONValue, _ outcome: Outcome) {
        let required: [JSONValue]
        if case .array(let names)? = schema["required"] { required = names } else { required = [] }
        let maximum = count("maxProperties", schema), minimum = count("minProperties", schema)
        if required.isEmpty && maximum == nil && minimum == nil { return }
        let keys = Set(entries.map { ScalarKey($0.0) })
        for case .string(let name) in required where !keys.contains(ScalarKey(name)) {
            outcome.fail("required", "missing required property '\(name)'")
            if outcome.isDone { return }
        }
        if let maximum, keys.count > maximum {
            outcome.fail("maxProperties", "has \(keys.count) properties, max \(maximum)")
        }
        if let minimum, keys.count < minimum {
            outcome.fail("minProperties", "has \(keys.count) properties, min \(minimum)")
        }
    }

    private func assertArray(_ elements: [JSONValue], _ schema: JSONValue, _ outcome: Outcome) {
        if let maximum = count("maxItems", schema), elements.count > maximum {
            outcome.fail("maxItems", "has \(elements.count) items, max \(maximum)")
        }
        if let minimum = count("minItems", schema), elements.count < minimum {
            outcome.fail("minItems", "has \(elements.count) items, min \(minimum)")
        }
        if case .bool(true)? = schema["uniqueItems"], !outcome.isDone {
            var seen = Set<JSONValue>(minimumCapacity: elements.count)
            if let i = elements.firstIndex(where: { !seen.insert($0).inserted }) {
                outcome.fail("uniqueItems", "item at index \(i) repeats an earlier item")
            }
        }
    }

    private func assertString(_ string: String, _ schema: JSONValue, _ outcome: Outcome) {
        let maximum = count("maxLength", schema), minimum = count("minLength", schema)
        if maximum != nil || minimum != nil {
            // JSON Schema counts code points, not grapheme clusters.
            let length = string.unicodeScalars.count
            if let maximum, length > maximum {
                outcome.fail("maxLength", "length \(length) exceeds max \(maximum)")
            }
            if let minimum, length < minimum {
                outcome.fail("minLength", "length \(length) below min \(minimum)")
            }
        }
        if case .string(let pattern)? = schema["pattern"], !outcome.isDone {
            switch matches(pattern, string) {
            case true?: break
            case false?: outcome.fail("pattern", "does not match pattern")
            case nil: outcome.fail("pattern", failure?.description ?? "cannot apply the pattern")
            }
        }
    }

    private func assertNumber(_ number: JSONNumber, _ schema: JSONValue, _ outcome: Outcome) {
        if case .number(let m)? = schema["maximum"], number.compared(to: m) > 0 {
            outcome.fail("maximum", "\(number) exceeds maximum \(m)")
        }
        if case .number(let m)? = schema["minimum"], number.compared(to: m) < 0 {
            outcome.fail("minimum", "\(number) below minimum \(m)")
        }
        if case .number(let m)? = schema["exclusiveMaximum"], number.compared(to: m) >= 0 {
            outcome.fail("exclusiveMaximum", "\(number) not less than \(m)")
        }
        if case .number(let m)? = schema["exclusiveMinimum"], number.compared(to: m) <= 0 {
            outcome.fail("exclusiveMinimum", "\(number) not greater than \(m)")
        }
        if case .number(let m)? = schema["multipleOf"], m.double != 0, !isMultiple(number, of: m) {
            outcome.fail("multipleOf", "\(number) is not a multiple of \(m)")
        }
    }

    private func isMultiple(_ number: JSONNumber, of divisor: JSONNumber) -> Bool {
        if let exact = number.isExactMultiple(of: divisor) { return exact }
        // Only reached for operands too large for the exact check. A quotient
        // that overflows cannot be told to be an integer.
        let quotient = number.double / divisor.double
        return quotient.isFinite && (quotient - quotient.rounded()).magnitude <= 1e-9 * max(1, quotient.magnitude)
    }

    // MARK: Types

    private func typeMatches(_ instance: JSONValue, _ type: JSONValue) -> Bool {
        func matches(_ name: String) -> Bool {
            if name == "integer", case .number(let n) = instance { return n.isInteger }
            return name == typeName(instance)
        }
        switch type {
        case .string(let name):
            return matches(name)
        case .array(let names):
            return names.contains {
                if case .string(let name) = $0 { return matches(name) }
                return false
            }
        default:
            return true
        }
    }

    private func typeName(_ instance: JSONValue) -> String {
        switch instance {
        case .null: return "null"
        case .bool: return "boolean"
        case .number: return "number"
        case .string: return "string"
        case .array: return "array"
        case .object: return "object"
        }
    }

    private func describe(_ type: JSONValue) -> String {
        switch type {
        case .string(let name): return "type \(name)"
        case .array(let names):
            let list = names.compactMap { if case .string(let s) = $0 { return s }; return nil } as [String]
            return "one of [\(list.joined(separator: ", "))]"
        default: return "any type"
        }
    }
}
