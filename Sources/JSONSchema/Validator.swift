import Foundation

/// Validates a JSON value against a JSON Schema.
///
/// The validator is stateless except for a recursion guard. It carries the
/// base URI in effect at each schema node so that `$ref` and the dialect's
/// id keyword resolve correctly.
public struct Validator: Sendable {
    let resolver: SchemaResolver
    let dialect: SchemaDialect

    public init(resolver: SchemaResolver, dialect: SchemaDialect) {
        self.resolver = resolver
        self.dialect = dialect
    }

    /// Validates `instance` against `schema`, where `base` is the base URI the
    /// document was loaded from. If `schema` carries the dialect's id keyword,
    /// that refines `base` for the whole document.
    public func validate(_ instance: JSONValue, schema: JSONValue, base: String) -> Bool {
        let effectiveBase = resolver.base(for: schema, in: base)
        return validate(instance, schema: schema, base: effectiveBase, depth: 0)
    }

    /// Guards against infinite recursion from circular `$ref`s.
    private func validate(_ instance: JSONValue, schema: JSONValue, base: String, depth: Int) -> Bool {
        if depth > 256 { return false }
        let nextDepth = depth + 1

        switch schema {
        case .bool(let b):
            return b
        case .object:
            break
        default:
            // A non-object, non-boolean schema is an annotation: always valid.
            return true
        }

        // `$ref` is handled first. In 2020-12 it applies alongside sibling
        // keywords; in 2019-09 and draft-07 it is exclusive.
        if let ref = schema["$ref"], case .string(let refStr) = ref {
            guard let target = resolver.resolve(refStr, against: base) else {
                return false
            }
            let refResult = validate(instance, schema: target.schema, base: target.base, depth: nextDepth)
            if dialect.refIsExclusive {
                return refResult
            }
            // 2020-12: also apply the sibling keywords.
            return refResult && validateKeywords(instance, schema: schema, base: base, depth: nextDepth, skipRef: true)
        }

        return validateKeywords(instance, schema: schema, base: base, depth: nextDepth)
    }

    /// Applies every keyword in `schema` except `$ref` (unless `skipRef` is
    /// false, in which case `$ref` is included too).
    private func validateKeywords(_ instance: JSONValue, schema: JSONValue, base: String, depth: Int, skipRef: Bool = false) -> Bool {
        // $ref (only reached when not exclusive, or via the non-ref path).
        if !skipRef, let ref = schema["$ref"], case .string(let refStr) = ref {
            guard let target = resolver.resolve(refStr, against: base) else { return false }
            return validate(instance, schema: target.schema, base: target.base, depth: depth)
        }

        // Composition.
        if let allOf = schema["allOf"], case .array(let schemas) = allOf {
            for s in schemas where !validate(instance, schema: s, base: base, depth: depth) { return false }
        }
        if let anyOf = schema["anyOf"], case .array(let schemas) = anyOf {
            if !schemas.contains(where: { validate(instance, schema: $0, base: base, depth: depth) }) { return false }
        }
        if let oneOf = schema["oneOf"], case .array(let schemas) = oneOf {
            let count = schemas.filter { validate(instance, schema: $0, base: base, depth: depth) }.count
            if count != 1 { return false }
        }
        if let not = schema["not"] {
            if validate(instance, schema: not, base: base, depth: depth) { return false }
        }
        if let ifSchema = schema["if"] {
            if validate(instance, schema: ifSchema, base: base, depth: depth) {
                if let then = schema["then"] {
                    if !validate(instance, schema: then, base: base, depth: depth) { return false }
                }
            } else if let elseSchema = schema["else"] {
                if !validate(instance, schema: elseSchema, base: base, depth: depth) { return false }
            }
        }

        // Applicators for objects.
        if case .object = instance {
            if let properties = schema["properties"], case .object(let props) = properties {
                for (key, propSchema) in props {
                    if let value = instance[key] {
                        let childBase = resolver.base(for: propSchema, in: base)
                        if !validate(value, schema: propSchema, base: childBase, depth: depth) { return false }
                    }
                }
            }
            if let patternProperties = schema["patternProperties"], case .object(let pprops) = patternProperties {
                for (pattern, propSchema) in pprops {
                    guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
                    for key in instance.keys {
                        if matches(regex, key) {
                            if let value = instance[key] {
                                let childBase = resolver.base(for: propSchema, in: base)
                                if !validate(value, schema: propSchema, base: childBase, depth: depth) { return false }
                            }
                        }
                    }
                }
            }
            if let additionalProperties = schema["additionalProperties"] {
                let matched = objectKeysMatched(instance, schema: schema, base: base)
                for key in instance.keys where !matched.contains(key) {
                    if let value = instance[key] {
                        switch additionalProperties {
                        case .bool(let b):
                            if !b { return false }
                        case .object:
                            let childBase = resolver.base(for: additionalProperties, in: base)
                            if !validate(value, schema: additionalProperties, base: childBase, depth: depth) { return false }
                        default:
                            break
                        }
                    }
                }
            }
            if let propertyNames = schema["propertyNames"] {
                for key in instance.keys {
                    let childBase = resolver.base(for: propertyNames, in: base)
                    if !validate(JSONValue.string(key), schema: propertyNames, base: childBase, depth: depth) { return false }
                }
            }
            if let dependentRequired = schema["dependentRequired"], case .object(let deps) = dependentRequired {
                for (prop, requiredList) in deps {
                    guard instance[prop] != nil else { continue }
                    guard case .array(let requiredProps) = requiredList else { continue }
                    for rp in requiredProps {
                        if case .string(let r) = rp, instance[r] == nil { return false }
                    }
                }
            }
            if let dependentSchemas = schema["dependentSchemas"], case .object(let deps) = dependentSchemas {
                for (prop, depSchema) in deps {
                    if instance[prop] != nil {
                        let childBase = resolver.base(for: depSchema, in: base)
                        if !validate(instance, schema: depSchema, base: childBase, depth: depth) { return false }
                    }
                }
            }
            // draft-07 `dependencies` (schema part).
            if let dependencies = schema["dependencies"], case .object(let deps) = dependencies {
                for (prop, dep) in deps {
                    guard instance[prop] != nil else { continue }
                    switch dep {
                    case .object:
                        let childBase = resolver.base(for: dep, in: base)
                        if !validate(instance, schema: dep, base: childBase, depth: depth) { return false }
                    case .array(let requiredProps):
                        for rp in requiredProps {
                            if case .string(let r) = rp, instance[r] == nil { return false }
                        }
                    default:
                        break
                    }
                }
            }
        }

        // Applicators for arrays.
        if case .array(let elements) = instance {
            switch dialect {
            case .draft07:
                // draft-07 `items` is a single schema applied to all elements.
                if let items = schema["items"], case .object = items {
                    for element in elements {
                        let childBase = resolver.base(for: items, in: base)
                        if !validate(element, schema: items, base: childBase, depth: depth) { return false }
                    }
                }
                if let additionalItems = schema["additionalItems"] {
                    // Without a tuple `items`, additionalItems applies to all.
                    for element in elements {
                        switch additionalItems {
                        case .bool(let b):
                            if !b { return false }
                        case .object:
                            let childBase = resolver.base(for: additionalItems, in: base)
                            if !validate(element, schema: additionalItems, base: childBase, depth: depth) { return false }
                        default:
                            break
                        }
                    }
                }
            case .v2019_09, .v2020_12:
                if let prefixItems = schema["prefixItems"], case .array(let prefix) = prefixItems {
                    for (i, element) in elements.enumerated() where i < prefix.count {
                        let childBase = resolver.base(for: prefix[i], in: base)
                        if !validate(element, schema: prefix[i], base: childBase, depth: depth) { return false }
                    }
                }
                if let items = schema["items"] {
                    for (i, element) in elements.enumerated() where i >= (prefixCount(schema)) {
                        let childBase = resolver.base(for: items, in: base)
                        if !validate(element, schema: items, base: childBase, depth: depth) { return false }
                    }
                }
            }
            if let contains = schema["contains"] {
                // `contains` requires at least `minContains` matching elements
                // (default 1); `maxContains` caps the number of matches.
                // Without `contains`, both min/maxContains are ignored.
                let matching = elements.filter { validate($0, schema: contains, base: base, depth: depth) }.count
                let minContains: Double
                if let mc = schema["minContains"], case .number(let n) = mc {
                    minContains = n.double
                } else {
                    minContains = 1
                }
                if Double(matching) < minContains { return false }
                if let maxC = schema["maxContains"], case .number(let n) = maxC {
                    if Double(matching) > n.double { return false }
                }
            }
            if let minItems = schema["minItems"], case .number(let n) = minItems {
                if elements.count < Int(n.double) { return false }
            }
            if let maxItems = schema["maxItems"], case .number(let n) = maxItems {
                if elements.count > Int(n.double) { return false }
            }
            if let uniqueItems = schema["uniqueItems"], case .bool(let b) = uniqueItems, b {
                if !elementsAreUnique(elements) { return false }
            }
        }

        // Scalar validation keywords.
        return validateScalars(instance, schema: schema, base: base)
    }

    private func prefixCount(_ schema: JSONValue) -> Int {
        if let prefixItems = schema["prefixItems"], case .array(let p) = prefixItems {
            return p.count
        }
        return 0
    }

    /// The set of object keys matched by `properties` or `patternProperties`.
    private func objectKeysMatched(_ instance: JSONValue, schema: JSONValue, base: String) -> Set<String> {
        var matched = Set<String>()
        if let properties = schema["properties"], case .object(let props) = properties {
            for (key, _) in props { matched.insert(key) }
        }
        if let patternProperties = schema["patternProperties"], case .object(let pprops) = patternProperties {
            for (pattern, _) in pprops {
                guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
                for key in instance.keys where matches(regex, key) {
                    matched.insert(key)
                }
            }
        }
        return matched
    }

    /// The scalar (non-applicator) validation keywords.
    private func validateScalars(_ instance: JSONValue, schema: JSONValue, base: String) -> Bool {
        if let type = schema["type"] {
            if !typeMatches(instance, type) { return false }
        }
        if let constValue = schema["const"] {
            if instance != constValue { return false }
        }
        if let enumValues = schema["enum"], case .array(let options) = enumValues {
            if !options.contains(where: { $0 == instance }) { return false }
        }
        if let required = schema["required"], case .array(let reqs) = required {
            // `required` only applies to objects; non-objects are valid.
            if case .object = instance {
                for r in reqs {
                    if case .string(let key) = r, instance[key] == nil { return false }
                }
            }
        }
        if let maxProperties = schema["maxProperties"], case .number(let n) = maxProperties {
            if case .object(let entries) = instance, entries.count > Int(n.double) { return false }
        }
        if let minProperties = schema["minProperties"], case .number(let n) = minProperties {
            if case .object(let entries) = instance, entries.count < Int(n.double) { return false }
        }
        if let maxLength = schema["maxLength"], case .number(let n) = maxLength {
            if case .string(let s) = instance, s.count > Int(n.double) { return false }
        }
        if let minLength = schema["minLength"], case .number(let n) = minLength {
            if case .string(let s) = instance, s.count < Int(n.double) { return false }
        }
        if let pattern = schema["pattern"], case .string(let p) = pattern {
            if case .string(let s) = instance {
                guard let regex = try? NSRegularExpression(pattern: p) else { return false }
                if !matches(regex, s) { return false }
            }
        }
        if case .number(let num) = instance {
            if let maximum = schema["maximum"], case .number(let m) = maximum {
                if num.double > m.double { return false }
            }
            if let minimum = schema["minimum"], case .number(let m) = minimum {
                if num.double < m.double { return false }
            }
            if let exclusiveMaximum = schema["exclusiveMaximum"] {
                if case .number(let m) = exclusiveMaximum, num.double >= m.double { return false }
            }
            if let exclusiveMinimum = schema["exclusiveMinimum"] {
                if case .number(let m) = exclusiveMinimum, num.double <= m.double { return false }
            }
            if let multipleOf = schema["multipleOf"], case .number(let m) = multipleOf {
                if m.double != 0 {
                    let quotient = num.double / m.double
                    // Overflow to infinity means the true quotient is not
                    // representable; the spec's test expects invalid.
                    if !quotient.isFinite { return false }
                    if (quotient - quotient.rounded()).magnitude > 1e-9 { return false }
                }
            }
        }
        return true
    }

    /// Whether `instance` matches the `type` keyword value.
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
        case .string(let t):
            return matchesOne(t)
        case .array(let types):
            for t in types {
                if case .string(let ts) = t, matchesOne(ts) { return true }
            }
            return false
        default:
            return true
        }
    }

    /// Whether any element of `elements` is equal to another.
    private func elementsAreUnique(_ elements: [JSONValue]) -> Bool {
        var seen: [JSONValue] = []
        for e in elements {
            if seen.contains(e) { return false }
            seen.append(e)
        }
        return true
    }

    /// Whether `regex` matches anywhere in `string`.
    private func matches(_ regex: NSRegularExpression, _ string: String) -> Bool {
        let range = NSRange(string.startIndex..., in: string)
        return regex.firstMatch(in: string, options: [], range: range) != nil
    }
}
