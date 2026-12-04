import Foundation

// MARK: - Output types

/// A single validation error, as reported by the basic and detailed output
/// formats.
public struct ValidationError: Sendable, Equatable {
    /// JSON pointer to the instance value that failed (empty string for the
    /// root).
    public let instancePath: String
    /// The schema keyword that failed (e.g. `"type"`, `"required"`).
    public let keyword: String
    /// A human-readable explanation.
    public let message: String

    public init(instancePath: String, keyword: String, message: String) {
        self.instancePath = instancePath
        self.keyword = keyword
        self.message = message
    }

    public var description: String {
        let loc = instancePath.isEmpty ? "(root)" : instancePath
        return "\(loc): \(keyword) — \(message)"
    }
}

/// A node in the detailed validation tree.
public struct ValidationResult: Sendable {
    /// Whether the instance is valid against this schema node.
    public let valid: Bool
    /// Errors found directly at this node (keyword failures, not from
    /// subschemas).
    public let errors: [ValidationError]
    /// Results for each subschema that was applied at this node.
    public let children: [ValidationChild]

    public init(valid: Bool, errors: [ValidationError], children: [ValidationChild]) {
        self.valid = valid
        self.errors = errors
        self.children = children
    }

    /// All errors in this subtree, including nested children, in document
    /// order.
    public var allErrors: [ValidationError] {
        errors + children.flatMap { $0.result.allErrors }
    }
}

/// A child node in a detailed validation tree: the result of applying one
/// subschema to one instance value.
public struct ValidationChild: Sendable {
    /// The keyword that produced this child (e.g. `"properties"`, `"items"`).
    public let keyword: String
    /// A label identifying which subschema/property/index this is.
    public let label: String
    /// The JSON pointer of the instance value this child validated.
    public let instancePath: String
    /// The child's result.
    public let result: ValidationResult

    public init(keyword: String, label: String, instancePath: String, result: ValidationResult) {
        self.keyword = keyword
        self.label = label
        self.instancePath = instancePath
        self.result = result
    }
}

// MARK: - Detailed validator

/// Produces basic and detailed validation output. It walks the schema and the
/// instance in parallel, recording every error instead of stopping at the
/// first one. It is independent of the flag path (`Validator.validate`).
public struct DetailedValidator: Sendable {
    private let resolver: SchemaResolver
    private let dialect: SchemaDialect
    private let validateFormats: Bool
    private let limits: ValidationLimits
    /// Collects a regular-expression timeout for the call in progress.
    private var box: LimitBox?

    public init(resolver: SchemaResolver, dialect: SchemaDialect, validateFormats: Bool = false, limits: ValidationLimits = ValidationLimits()) {
        self.resolver = resolver
        self.dialect = dialect
        self.validateFormats = validateFormats
        self.limits = limits
    }

    /// Detailed output: a tree mirroring the schema applicators.
    public func validateDetailed(_ instance: JSONValue, schema: JSONValue, base: String) -> ValidationResult {
        var call = self
        let box = LimitBox()
        call.box = box
        let result = call.walk(instance, depth: 0, schema: schema, base: base, instancePath: "")
        guard let failure = box.failure else { return result }
        let error = ValidationError(instancePath: "", keyword: "pattern", message: failure.description)
        return ValidationResult(valid: false, errors: result.errors + [error], children: result.children)
    }

    /// Basic output: a flat list of every error in the instance.
    public func validateBasic(_ instance: JSONValue, schema: JSONValue, base: String) -> [ValidationError] {
        validateDetailed(instance, schema: schema, base: base).allErrors
    }

    // MARK: Walk

    private func walk(_ instance: JSONValue, depth: Int, schema: JSONValue, base: String, instancePath: String) -> ValidationResult {
        var errors: [ValidationError] = []
        var children: [ValidationChild] = []

        if depth > limits.maxDepth {
            let error = ValidationError(instancePath: instancePath, keyword: "depth", message: "schema nesting deeper than \(limits.maxDepth)")
            return ValidationResult(valid: false, errors: [error], children: [])
        }

        // `$ref`.
        if let ref = schema["$ref"], case .string(let refStr) = ref {
            if let target = resolver.resolve(refStr, against: base) {
                let child = walk(instance, depth: depth + 1, schema: target.schema, base: target.base, instancePath: instancePath)
                children.append(ValidationChild(keyword: "$ref", label: refStr, instancePath: instancePath, result: child))
                if !dialect.refIsExclusive {
                    let sib = walkKeywords(instance, depth: depth + 1, schema: schema, base: base, instancePath: instancePath, skipRef: true)
                    errors += sib.errors
                    children += sib.children
                }
            } else {
                errors.append(ValidationError(instancePath: instancePath, keyword: "$ref", message: "unresolvable reference \(refStr)"))
            }
            return finish(instance, schema: schema, base: base, instancePath: instancePath, errors: errors, children: children)
        }

        let kw = walkKeywords(instance, depth: depth + 1, schema: schema, base: base, instancePath: instancePath)
        errors += kw.errors
        children += kw.children
        return finish(instance, schema: schema, base: base, instancePath: instancePath, errors: errors, children: children)
    }

    /// Applies every keyword except `$ref` (unless `skipRef`), recording
    /// errors and children.
    private func walkKeywords(_ instance: JSONValue, depth: Int, schema: JSONValue, base: String, instancePath: String, skipRef: Bool = false) -> (errors: [ValidationError], children: [ValidationChild]) {
        var errors: [ValidationError] = []
        var children: [ValidationChild] = []

        // Composition.
        if let allOf = schema["allOf"], case .array(let schemas) = allOf {
            for (i, s) in schemas.enumerated() {
                let childBase = resolver.base(for: s, in: base)
                let r = walk(instance, depth: depth + 1, schema: s, base: childBase, instancePath: instancePath)
                children.append(ValidationChild(keyword: "allOf", label: String(i), instancePath: instancePath, result: r))
            }
        }
        if let anyOf = schema["anyOf"], case .array(let schemas) = anyOf {
            var anyValid = false
            for (i, s) in schemas.enumerated() {
                let childBase = resolver.base(for: s, in: base)
                let r = walk(instance, depth: depth + 1, schema: s, base: childBase, instancePath: instancePath)
                if r.valid { anyValid = true }
                children.append(ValidationChild(keyword: "anyOf", label: String(i), instancePath: instancePath, result: r))
            }
            if !anyValid {
                errors.append(ValidationError(instancePath: instancePath, keyword: "anyOf", message: "does not match any of the anyOf schemas"))
            }
        }
        if let oneOf = schema["oneOf"], case .array(let schemas) = oneOf {
            var count = 0
            for (i, s) in schemas.enumerated() {
                let childBase = resolver.base(for: s, in: base)
                let r = walk(instance, depth: depth + 1, schema: s, base: childBase, instancePath: instancePath)
                if r.valid { count += 1 }
                children.append(ValidationChild(keyword: "oneOf", label: String(i), instancePath: instancePath, result: r))
            }
            if count != 1 {
                errors.append(ValidationError(instancePath: instancePath, keyword: "oneOf", message: "matches \(count) of the oneOf schemas (expected exactly 1)"))
            }
        }
        if let not = schema["not"] {
            let childBase = resolver.base(for: not, in: base)
            let r = walk(instance, depth: depth + 1, schema: not, base: childBase, instancePath: instancePath)
            children.append(ValidationChild(keyword: "not", label: "", instancePath: instancePath, result: r))
            if r.valid {
                errors.append(ValidationError(instancePath: instancePath, keyword: "not", message: "must not be valid against the not schema"))
            }
        }
        if let ifSchema = schema["if"] {
            let ifBase = resolver.base(for: ifSchema, in: base)
            let ifResult = walk(instance, depth: depth + 1, schema: ifSchema, base: ifBase, instancePath: instancePath)
            children.append(ValidationChild(keyword: "if", label: "", instancePath: instancePath, result: ifResult))
            if ifResult.valid {
                if let then = schema["then"] {
                    let thenBase = resolver.base(for: then, in: base)
                    let r = walk(instance, depth: depth + 1, schema: then, base: thenBase, instancePath: instancePath)
                    children.append(ValidationChild(keyword: "then", label: "", instancePath: instancePath, result: r))
                }
            } else if let elseSchema = schema["else"] {
                let elseBase = resolver.base(for: elseSchema, in: base)
                let r = walk(instance, depth: depth + 1, schema: elseSchema, base: elseBase, instancePath: instancePath)
                children.append(ValidationChild(keyword: "else", label: "", instancePath: instancePath, result: r))

            }
        }

        // Object applicators.
        if case .object = instance {
            if let properties = schema["properties"], case .object(let props) = properties {
                for (key, propSchema) in props {
                    if let value = instance[key] {
                        let childBase = resolver.base(for: propSchema, in: base)
                        let r = walk(value, depth: depth + 1, schema: propSchema, base: childBase, instancePath: pointer(instancePath, key))
                        children.append(ValidationChild(keyword: "properties", label: key, instancePath: pointer(instancePath, key), result: r))

                    }
                }
            }
            if let patternProperties = schema["patternProperties"], case .object(let pprops) = patternProperties {
                for (pattern, propSchema) in pprops {
                    let box = LimitBox()
                    guard let regex = limits.compile(pattern, box: box) else {
                        errors.append(ValidationError(instancePath: instancePath, keyword: "patternProperties", message: box.failure?.description ?? "unusable pattern"))
                        continue
                    }
                    for key in instance.keys where matches(regex, key) {
                        if let value = instance[key] {
                            let childBase = resolver.base(for: propSchema, in: base)
                            let r = walk(value, depth: depth + 1, schema: propSchema, base: childBase, instancePath: pointer(instancePath, key))
                            children.append(ValidationChild(keyword: "patternProperties", label: pattern, instancePath: pointer(instancePath, key), result: r))

                        }
                    }
                }
            }
            if let additionalProperties = schema["additionalProperties"] {
                let matched = objectKeysMatched(instance, schema: schema, base: base)
                for key in instance.keys where !matched.contains(ScalarKey(key)) {
                    if let value = instance[key] {
                        switch additionalProperties {
                        case .bool(let b):
                            if !b {
                                errors.append(ValidationError(instancePath: pointer(instancePath, key), keyword: "additionalProperties", message: "additional property '\(key)' is not allowed"))
                            }
                        case .object:
                            let childBase = resolver.base(for: additionalProperties, in: base)
                            let r = walk(value, depth: depth + 1, schema: additionalProperties, base: childBase, instancePath: pointer(instancePath, key))
                            children.append(ValidationChild(keyword: "additionalProperties", label: key, instancePath: pointer(instancePath, key), result: r))

                        default:
                            break
                        }
                    }
                }
            }
            if let propertyNames = schema["propertyNames"] {
                for key in instance.keys {
                    let childBase = resolver.base(for: propertyNames, in: base)
                    let r = walk(JSONValue.string(key), depth: depth + 1, schema: propertyNames, base: childBase, instancePath: pointer(instancePath, key))
                    children.append(ValidationChild(keyword: "propertyNames", label: key, instancePath: pointer(instancePath, key), result: r))

                }
            }
            if let dependentSchemas = schema["dependentSchemas"], case .object(let deps) = dependentSchemas {
                for (prop, depSchema) in deps where instance[prop] != nil {
                    let childBase = resolver.base(for: depSchema, in: base)
                    let r = walk(instance, depth: depth + 1, schema: depSchema, base: childBase, instancePath: instancePath)
                    children.append(ValidationChild(keyword: "dependentSchemas", label: prop, instancePath: instancePath, result: r))

                }
            }
            if let dependencies = schema["dependencies"], case .object(let deps) = dependencies {
                for (prop, dep) in deps where instance[prop] != nil {
                    switch dep {
                    case .object:
                        let childBase = resolver.base(for: dep, in: base)
                        let r = walk(instance, depth: depth + 1, schema: dep, base: childBase, instancePath: instancePath)
                        children.append(ValidationChild(keyword: "dependencies", label: prop, instancePath: instancePath, result: r))

                    case .array(let requiredProps):
                        for rp in requiredProps {
                            if case .string(let r) = rp, instance[r] == nil {
                                errors.append(ValidationError(instancePath: instancePath, keyword: "dependencies", message: "property '\(prop)' requires '\(r)'"))
                            }
                        }
                    case .bool(let b):
                        if !b {
                            errors.append(ValidationError(instancePath: instancePath, keyword: "dependencies", message: "property '\(prop)' is not allowed"))
                        }
                    default:
                        break
                    }
                }
            }
        }

        // Array applicators.
        if case .array(let elements) = instance {
            switch dialect {
            case .draft07:
                if let items = schema["items"] {
                    switch items {
                    case .array(let tuple):
                        for (i, element) in elements.enumerated() where i < tuple.count {
                            let childBase = resolver.base(for: tuple[i], in: base)
                            let r = walk(element, depth: depth + 1, schema: tuple[i], base: childBase, instancePath: pointer(instancePath, i))
                            children.append(ValidationChild(keyword: "items", label: String(i), instancePath: pointer(instancePath, i), result: r))

                        }
                        if let additionalItems = schema["additionalItems"] {
                            for (i, element) in elements.enumerated() where i >= tuple.count {
                                switch additionalItems {
                                case .bool(let b):
                                    if !b {
                                        errors.append(ValidationError(instancePath: pointer(instancePath, i), keyword: "additionalItems", message: "additional item at index \(i) is not allowed"))
                                    }
                                case .object:
                                    let childBase = resolver.base(for: additionalItems, in: base)
                                    let r = walk(element, depth: depth + 1, schema: additionalItems, base: childBase, instancePath: pointer(instancePath, i))
                                    children.append(ValidationChild(keyword: "additionalItems", label: String(i), instancePath: pointer(instancePath, i), result: r))

                                default:
                                    break
                                }
                            }
                        }
                    default:
                        for (i, element) in elements.enumerated() {
                            let childBase = resolver.base(for: items, in: base)
                            let r = walk(element, depth: depth + 1, schema: items, base: childBase, instancePath: pointer(instancePath, i))
                            children.append(ValidationChild(keyword: "items", label: String(i), instancePath: pointer(instancePath, i), result: r))

                        }
                    }
                }
            case .v2019_09:
                if let items = schema["items"] {
                    switch items {
                    case .array(let tuple):
                        for (i, element) in elements.enumerated() where i < tuple.count {
                            let childBase = resolver.base(for: tuple[i], in: base)
                            let r = walk(element, depth: depth + 1, schema: tuple[i], base: childBase, instancePath: pointer(instancePath, i))
                            children.append(ValidationChild(keyword: "items", label: String(i), instancePath: pointer(instancePath, i), result: r))

                        }
                        if let additionalItems = schema["additionalItems"] {
                            for (i, element) in elements.enumerated() where i >= tuple.count {
                                switch additionalItems {
                                case .bool(let b):
                                    if !b {
                                        errors.append(ValidationError(instancePath: pointer(instancePath, i), keyword: "additionalItems", message: "additional item at index \(i) is not allowed"))
                                    }
                                case .object:
                                    let childBase = resolver.base(for: additionalItems, in: base)
                                    let r = walk(element, depth: depth + 1, schema: additionalItems, base: childBase, instancePath: pointer(instancePath, i))
                                    children.append(ValidationChild(keyword: "additionalItems", label: String(i), instancePath: pointer(instancePath, i), result: r))

                                default:
                                    break
                                }
                            }
                        }
                    default:
                        for (i, element) in elements.enumerated() {
                            let childBase = resolver.base(for: items, in: base)
                            let r = walk(element, depth: depth + 1, schema: items, base: childBase, instancePath: pointer(instancePath, i))
                            children.append(ValidationChild(keyword: "items", label: String(i), instancePath: pointer(instancePath, i), result: r))

                        }
                    }
                }
            case .v2020_12:
                if let prefixItems = schema["prefixItems"], case .array(let prefix) = prefixItems {
                    for (i, element) in elements.enumerated() where i < prefix.count {
                        let childBase = resolver.base(for: prefix[i], in: base)
                        let r = walk(element, depth: depth + 1, schema: prefix[i], base: childBase, instancePath: pointer(instancePath, i))
                        children.append(ValidationChild(keyword: "prefixItems", label: String(i), instancePath: pointer(instancePath, i), result: r))

                    }
                }
                if let items = schema["items"] {
                    let start = prefixCount(schema)
                    for (i, element) in elements.enumerated() where i >= start {
                        let childBase = resolver.base(for: items, in: base)
                        let r = walk(element, depth: depth + 1, schema: items, base: childBase, instancePath: pointer(instancePath, i))
                        children.append(ValidationChild(keyword: "items", label: String(i), instancePath: pointer(instancePath, i), result: r))

                    }
                }
            }
            if let contains = schema["contains"] {
                let containsBase = resolver.base(for: contains, in: base)
                var matching = 0
                for (i, element) in elements.enumerated() {
                    let r = walk(element, depth: depth + 1, schema: contains, base: containsBase, instancePath: pointer(instancePath, i))
                    if r.valid { matching += 1 }
                    children.append(ValidationChild(keyword: "contains", label: String(i), instancePath: pointer(instancePath, i), result: r))
                }
                let minContains: Double = {
                    if let mc = schema["minContains"], case .number(let n) = mc { return n.double }
                    return 1
                }()
                if Double(matching) < minContains {
                    errors.append(ValidationError(instancePath: instancePath, keyword: "contains", message: "fewer than \(JSONNumber(minContains).clampedInt) items match the contains schema"))
                }
            }
        }

        // Scalar keywords.
        errors += scalarErrors(instance, schema: schema, base: base, instancePath: instancePath)

        return (errors, children)
    }

    /// Finalizes a node: `valid` is true only when there are no errors and no
    /// invalid children.
    private func finish(_ instance: JSONValue, schema: JSONValue, base: String, instancePath: String, errors: [ValidationError], children: [ValidationChild]) -> ValidationResult {
        let childValid = children.allSatisfy { $0.result.valid }
        return ValidationResult(valid: errors.isEmpty && childValid, errors: errors, children: children)
    }

    // MARK: Scalar errors

    private func scalarErrors(_ instance: JSONValue, schema: JSONValue, base: String, instancePath: String) -> [ValidationError] {
        var errors: [ValidationError] = []
        if let type = schema["type"] {
            if !typeMatches(instance, type) {
                errors.append(ValidationError(instancePath: instancePath, keyword: "type", message: "expected \(describe(type)), got \(describeType(instance))"))
            }
        }
        if let constValue = schema["const"] {
            if instance != constValue {
                errors.append(ValidationError(instancePath: instancePath, keyword: "const", message: "must equal the const value"))
            }
        }
        if let enumValues = schema["enum"], case .array(let options) = enumValues {
            if !options.contains(where: { $0 == instance }) {
                errors.append(ValidationError(instancePath: instancePath, keyword: "enum", message: "must be one of the enum values"))
            }
        }
        if let required = schema["required"], case .array(let reqs) = required {
            if case .object = instance {
                for r in reqs {
                    if case .string(let key) = r, instance[key] == nil {
                        errors.append(ValidationError(instancePath: instancePath, keyword: "required", message: "missing required property '\(key)'"))
                    }
                }
            }
        }
        if let maxProperties = schema["maxProperties"], case .number(let n) = maxProperties {
            if case .object(let entries) = instance, entries.count > n.clampedInt {
                errors.append(ValidationError(instancePath: instancePath, keyword: "maxProperties", message: "has \(entries.count) properties, max \(n.clampedInt)"))
            }
        }
        if let minProperties = schema["minProperties"], case .number(let n) = minProperties {
            if case .object(let entries) = instance, entries.count < n.clampedInt {
                errors.append(ValidationError(instancePath: instancePath, keyword: "minProperties", message: "has \(entries.count) properties, min \(n.clampedInt)"))
            }
        }
        if let maxLength = schema["maxLength"], case .number(let n) = maxLength {
            if case .string(let s) = instance, s.unicodeScalars.count > n.clampedInt {
                errors.append(ValidationError(instancePath: instancePath, keyword: "maxLength", message: "length \(s.unicodeScalars.count) exceeds max \(n.clampedInt)"))
            }
        }
        if let minLength = schema["minLength"], case .number(let n) = minLength {
            if case .string(let s) = instance, s.unicodeScalars.count < n.clampedInt {
                errors.append(ValidationError(instancePath: instancePath, keyword: "minLength", message: "length \(s.unicodeScalars.count) below min \(n.clampedInt)"))
            }
        }
        if let pattern = schema["pattern"], case .string(let p) = pattern {
            if case .string(let s) = instance {
                let box = LimitBox()
                if let regex = limits.compile(p, box: box),
                   let ok = match(regex, s, local: box), !ok {
                    errors.append(ValidationError(instancePath: instancePath, keyword: "pattern", message: "does not match pattern"))
                }
                if let failure = box.failure {
                    errors.append(ValidationError(instancePath: instancePath, keyword: "pattern", message: failure.description))
                }
            }
        }
        if case .number(let num) = instance {
            if let maximum = schema["maximum"], case .number(let m) = maximum, num.compared(to: m) > 0 {
                errors.append(ValidationError(instancePath: instancePath, keyword: "maximum", message: "\(num) exceeds maximum \(m)"))
            }
            if let minimum = schema["minimum"], case .number(let m) = minimum, num.compared(to: m) < 0 {
                errors.append(ValidationError(instancePath: instancePath, keyword: "minimum", message: "\(num) below minimum \(m)"))
            }
            if let exclusiveMaximum = schema["exclusiveMaximum"], case .number(let m) = exclusiveMaximum, num.compared(to: m) >= 0 {
                errors.append(ValidationError(instancePath: instancePath, keyword: "exclusiveMaximum", message: "\(num) not less than \(m)"))
            }
            if let exclusiveMinimum = schema["exclusiveMinimum"], case .number(let m) = exclusiveMinimum, num.compared(to: m) <= 0 {
                errors.append(ValidationError(instancePath: instancePath, keyword: "exclusiveMinimum", message: "\(num) not greater than \(m)"))
            }
            if let multipleOf = schema["multipleOf"], case .number(let m) = multipleOf, m.double != 0 {
                let quotient = num.double / m.double
                let multiple: Bool
                if let exact = num.isExactMultiple(of: m) {
                    multiple = exact
                } else {
                    multiple = quotient.isFinite && (quotient - quotient.rounded()).magnitude <= 1e-9 * max(1, quotient.magnitude)
                }
                if !multiple {
                    errors.append(ValidationError(instancePath: instancePath, keyword: "multipleOf", message: "\(num) is not a multiple of \(m)"))
                }
            }
        }
        if validateFormats, let format = schema["format"], case .string(let fmt) = format {
            if case .string(let s) = instance, !Formats.matches(fmt, s) {
                errors.append(ValidationError(instancePath: instancePath, keyword: "format", message: "does not match format '\(fmt)'"))
            }
        }
        return errors
    }

    // MARK: Helpers

    private func prefixCount(_ schema: JSONValue) -> Int {
        if let prefixItems = schema["prefixItems"], case .array(let p) = prefixItems { return p.count }
        return 0
    }

    private func objectKeysMatched(_ instance: JSONValue, schema: JSONValue, base: String) -> Set<ScalarKey> {
        var matched = Set<ScalarKey>()
        if let properties = schema["properties"], case .object(let props) = properties {
            for (key, _) in props { matched.insert(ScalarKey(key)) }
        }
        if let patternProperties = schema["patternProperties"], case .object(let pprops) = patternProperties {
            for (pattern, _) in pprops {
                guard let regex = limits.compile(pattern, box: nil) else { continue }
                for key in instance.keys where matches(regex, key) { matched.insert(ScalarKey(key)) }
            }
        }
        return matched
    }

    private func pointer(_ parent: String, _ key: String) -> String {
        let escaped = key.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1")
        return parent + "/" + escaped
    }

    private func pointer(_ parent: String, _ index: Int) -> String {
        parent + "/" + String(index)
    }

    private func typeMatches(_ instance: JSONValue, _ type: JSONValue) -> Bool {
        func matchesOne(_ t: String) -> Bool {
            switch t {
            case "null": return instance.isNull
            case "boolean": return instance.isBool
            case "number": return instance.isNumber
            case "integer":
                if case .number(let n) = instance { return n.isInteger }
                return false
            case "string": return instance.isString
            case "array": return instance.isArray
            case "object": return instance.isObject
            default: return false
            }
        }
        switch type {
        case .string(let t): return matchesOne(t)
        case .array(let types):
            for t in types { if case .string(let ts) = t, matchesOne(ts) { return true } }
            return false
        default: return true
        }
    }

    private func describe(_ type: JSONValue) -> String {
        switch type {
        case .string(let t): return "type \(t)"
        case .array(let types):
            let names = types.compactMap { if case .string(let s) = $0 { return s }; return nil }
            return "one of [\(names.joined(separator: ", "))]"
        default: return "any type"
        }
    }

    private func describeType(_ instance: JSONValue) -> String {
        switch instance {
        case .null: return "null"
        case .bool: return "boolean"
        case .number: return "number"
        case .string: return "string"
        case .array: return "array"
        case .object: return "object"
        }
    }

    private func matches(_ regex: NSRegularExpression, _ string: String) -> Bool {
        match(regex, string, local: nil) ?? false
    }

    /// Runs one match under the limits; once a match has timed out in this
    /// call, later ones are skipped.
    private func match(_ regex: NSRegularExpression, _ string: String, local: LimitBox?) -> Bool? {
        if box?.failure != nil { return nil }
        let probe = local ?? LimitBox()
        let result = limits.match(regex, string, box: probe)
        if let failure = probe.failure, case .regexTimedOut = failure { box?.record(failure) }
        return result
    }
}

// MARK: - Convenience entry points on Validator

public extension Validator {
    /// Basic output: a flat list of every error in the instance.
    func validateBasic(_ instance: JSONValue, schema: JSONValue, base: String) -> [ValidationError] {
        DetailedValidator(resolver: resolver, dialect: dialect, validateFormats: validateFormats, limits: limits)
            .validateBasic(instance, schema: schema, base: base)
    }

    /// Detailed output: a tree mirroring the schema applicators.
    func validateDetailed(_ instance: JSONValue, schema: JSONValue, base: String) -> ValidationResult {
        DetailedValidator(resolver: resolver, dialect: dialect, validateFormats: validateFormats, limits: limits)
            .validateDetailed(instance, schema: schema, base: base)
    }
}
