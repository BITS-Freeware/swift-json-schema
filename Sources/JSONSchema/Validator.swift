import Foundation

/// Tracks which parts of the current instance node have been evaluated by
/// applicators at this node. `unevaluatedProperties` and `unevaluatedItems`
/// consult this to decide which properties/items are "unevaluated".
///
/// A property key is marked evaluated when an applicator at this node
/// (`properties`, `patternProperties`, `additionalProperties`, `allOf`,
/// `anyOf`, `oneOf`, `if`/`then`/`else`, `$ref`, `dependentSchemas`) validates
/// it. An item index is marked evaluated when an array applicator at this node
/// (`prefixItems`, `items`, `allOf`, `anyOf`, `oneOf`, `if`/`then`/`else`,
/// `$ref`) validates it. `not` never contributes.
struct Evaluated: Sendable {
    var properties: Set<ScalarKey> = []
    var items: Set<Int> = []

    mutating func merge(_ other: Evaluated) {
        properties.formUnion(other.properties)
        items.formUnion(other.items)
    }
}

/// Validates a JSON value against a JSON Schema.
///
/// The validator threads an `Evaluated` state through the recursion so that
/// `unevaluatedProperties`/`unevaluatedItems` can see which keys/indices were
/// already covered by sibling applicators at the same instance node.
public struct Validator: Sendable {
    let resolver: SchemaResolver
    let dialect: SchemaDialect
    /// When true, the `format` keyword is an assertion: a string that does not
    /// match the named format fails validation. When false (the default),
    /// `format` is an annotation and never affects validity. This matches the
    /// 2020-12 default (format is annotation-only unless the format-assertion
    /// vocabulary is active) and the draft-07/2019-09 convention that format
    /// is advisory.
    let validateFormats: Bool
    /// Depth, regular-expression and input-size limits.
    public let limits: ValidationLimits
    /// Collects the first limit failure of the call in progress.
    var box: LimitBox?

    public init(resolver: SchemaResolver, dialect: SchemaDialect, validateFormats: Bool = false, limits: ValidationLimits = ValidationLimits()) {
        self.resolver = resolver
        self.dialect = dialect
        self.validateFormats = validateFormats
        self.limits = limits
    }

    /// Validates `instance` against `schema`, where `base` is the base URI the
    /// document was loaded from. If `schema` carries the dialect's id keyword,
    /// that refines `base` for the whole document.
    ///
    /// Returns false when a limit is hit (nesting deeper than
    /// `limits.maxDepth`, or an unusable `pattern`); use `validateChecked` to
    /// tell that apart from an instance that is simply invalid.
    public func validate(_ instance: JSONValue, schema: JSONValue, base: String) -> Bool {
        var call = self
        let box = LimitBox()
        call.box = box
        let result = call.run(instance, schema: schema, base: base)
        return result && box.failure == nil
    }

    /// Like `validate`, but throws `ValidationLimitError` when a limit stops
    /// validation instead of reporting the instance as invalid.
    public func validateChecked(_ instance: JSONValue, schema: JSONValue, base: String) throws -> Bool {
        var call = self
        let box = LimitBox()
        call.box = box
        let result = call.run(instance, schema: schema, base: base)
        if let failure = box.failure { throw failure }
        return result
    }

    private func run(_ instance: JSONValue, schema: JSONValue, base: String) -> Bool {
        let effectiveBase = resolver.base(for: schema, in: base)
        var evaluated = Evaluated()
        // The dynamic scope starts with the root resource's base (outermost).
        // The active vocabularies are fixed by the root document's `$schema`
        // (see SchemaResolver.validationEnabled); validation keywords are
        // skipped when the validation vocabulary is not active.
        let validationEnabled = resolver.validationEnabled(root: schema)
        return validate(instance, schema: schema, base: effectiveBase, refBase: effectiveBase, depth: 0, evaluated: &evaluated, dynamicScope: [effectiveBase], validationEnabled: validationEnabled)
    }

    /// Guards against infinite recursion from circular `$ref`s.
    ///
    /// `dynamicScope` is the ordered list of base URIs of the schema resources
    /// on the current evaluation path, outermost first; its last element is
    /// `base` (the resource containing `schema`). It is used by `$dynamicRef`.
    private func validate(_ instance: JSONValue, schema: JSONValue, base: String, refBase: String, depth: Int, evaluated: inout Evaluated, dynamicScope: [String], validationEnabled: Bool) -> Bool {
        if depth > limits.maxDepth {
            box?.record(.depthExceeded(limit: limits.maxDepth))
            return false
        }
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
        // keywords; in 2019-09 and draft-07 it is exclusive. The referenced
        // schema applies to the same instance, so it shares `evaluated`.
        // Following a reference is, for dynamic-scope purposes, no different
        // from descending into a subschema: if the target is in a different
        // resource, its base is pushed onto the dynamic scope.
        //
        // `refBase` is the base URI in effect *before* this node's `$id` was
        // applied (i.e. the parent's base). A `$ref` sibling to a `$id`
        // resolves its document part against the parent's base, but a
        // fragment-only ref (empty docPart) resolves against the node's own
        // base, since it refers to a location within the current document.
        if let ref = schema["$ref"], case .string(let refStr) = ref {
            let hashIdx = refStr.firstIndex(of: "#")
            let docPart = hashIdx.map { idx in String(refStr[..<idx]) } ?? refStr
            let resolveBase = docPart.isEmpty ? base : refBase
            guard let target = resolver.resolve(refStr, against: resolveBase) else {
                return false
            }
            let targetScope = target.base == base ? dynamicScope : dynamicScope + [target.base]
            let refResult = validate(instance, schema: target.schema, base: target.base, refBase: target.base, depth: nextDepth, evaluated: &evaluated, dynamicScope: targetScope, validationEnabled: validationEnabled)
            if dialect.refIsExclusive {
                return refResult
            }
            // 2020-12: also apply the sibling keywords. They stay in the
            // referencing resource, so they keep the original dynamic scope.
            return refResult && validateKeywords(instance, schema: schema, base: base, refBase: refBase, depth: nextDepth, skipRef: true, evaluated: &evaluated, dynamicScope: dynamicScope, validationEnabled: validationEnabled)
        }

        // `$dynamicRef` (2020-12 only). It resolves to the outermost matching
        // `$dynamicAnchor` in the dynamic scope, falling back to a normal
        // `$anchor` lookup. Like `$ref` in 2020-12 it applies alongside
        // sibling keywords, which stay in the referencing resource.
        if dialect == .v2020_12, let dynRef = schema["$dynamicRef"], case .string(let dynRefStr) = dynRef {
            guard let target = resolver.resolveDynamic(dynRefStr, against: base, dynamicScope: dynamicScope) else {
                return false
            }
            let targetScope = target.base == base ? dynamicScope : dynamicScope + [target.base]
            let dynResult = validate(instance, schema: target.schema, base: target.base, refBase: target.base, depth: nextDepth, evaluated: &evaluated, dynamicScope: targetScope, validationEnabled: validationEnabled)
            return dynResult && validateKeywords(instance, schema: schema, base: base, refBase: refBase, depth: nextDepth, skipRef: true, evaluated: &evaluated, dynamicScope: dynamicScope, validationEnabled: validationEnabled)
        }

        // `$recursiveRef` (2019-09 only). It resolves to the nearest
        // `$recursiveAnchor` node in the dynamic scope (innermost first) when
        // the target resource carries one, otherwise it behaves like a
        // normal `$ref`. Like `$ref` in 2019-09 it applies alongside sibling
        // keywords, which stay in the referencing resource.
        if dialect == .v2019_09, let recRef = schema["$recursiveRef"], case .string(let recRefStr) = recRef {
            guard let target = resolver.resolveRecursive(recRefStr, against: base, dynamicScope: dynamicScope) else {
                return false
            }
            let targetScope = target.base == base ? dynamicScope : dynamicScope + [target.base]
            let recResult = validate(instance, schema: target.schema, base: target.base, refBase: target.base, depth: nextDepth, evaluated: &evaluated, dynamicScope: targetScope, validationEnabled: validationEnabled)
            return recResult && validateKeywords(instance, schema: schema, base: base, refBase: refBase, depth: nextDepth, skipRef: true, evaluated: &evaluated, dynamicScope: dynamicScope, validationEnabled: validationEnabled)
        }

        return validateKeywords(instance, schema: schema, base: base, refBase: refBase, depth: nextDepth, evaluated: &evaluated, dynamicScope: dynamicScope, validationEnabled: validationEnabled)
    }

    /// Applies every keyword in `schema` except `$ref` (unless `skipRef` is
    /// false, in which case `$ref` is included too).
    ///
    /// `dynamicScope` is the ordered list of base URIs of the schema resources
    /// on the current evaluation path, outermost first; its last element is
    /// `base`. Descending into a subschema in a different resource pushes that
    /// resource's base onto the scope.
    private func validateKeywords(_ instance: JSONValue, schema: JSONValue, base: String, refBase: String, depth: Int, skipRef: Bool = false, evaluated: inout Evaluated, dynamicScope: [String], validationEnabled: Bool) -> Bool {
        // $ref (only reached when not exclusive, or via the non-ref path).
        if !skipRef, let ref = schema["$ref"], case .string(let refStr) = ref {
            let hashIdx = refStr.firstIndex(of: "#")
            let docPart = hashIdx.map { idx in String(refStr[..<idx]) } ?? refStr
            let resolveBase = docPart.isEmpty ? base : refBase
            guard let target = resolver.resolve(refStr, against: resolveBase) else { return false }
            let targetScope = target.base == base ? dynamicScope : dynamicScope + [target.base]
            return validate(instance, schema: target.schema, base: target.base, refBase: target.base, depth: depth, evaluated: &evaluated, dynamicScope: targetScope, validationEnabled: validationEnabled)
        }

        // Composition.
        //
        // Each composition subschema validates the same instance but starts
        // from a fresh evaluated set, so a sibling `unevaluated*` inside one
        // branch cannot see what another branch evaluated ("cousins"). The
        // composition keyword as a whole merges the evaluated state of its
        // subschemas into this node's set, so a `unevaluated*` at the parent
        // level sees what the composition evaluated. `anyOf`/`oneOf` merge
        // only the matching branches. `if` always contributes; `then`/`else`
        // contribute when they run. `not` never contributes.
        if let allOf = schema["allOf"], case .array(let schemas) = allOf {
            for s in schemas {
                let childBase = resolver.base(for: s, in: base)
                let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                var sub = Evaluated()
                if !validate(instance, schema: s, base: childBase, refBase: base, depth: depth, evaluated: &sub, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                evaluated.merge(sub)
            }
        }
        if let anyOf = schema["anyOf"], case .array(let schemas) = anyOf {
            var anyValid = false
            for s in schemas {
                let childBase = resolver.base(for: s, in: base)
                let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                var sub = Evaluated()
                if validate(instance, schema: s, base: childBase, refBase: base, depth: depth, evaluated: &sub, dynamicScope: childScope, validationEnabled: validationEnabled) {
                    anyValid = true
                    evaluated.merge(sub)
                }
            }
            if !anyValid { return false }
        }
        if let oneOf = schema["oneOf"], case .array(let schemas) = oneOf {
            var count = 0
            for s in schemas {
                let childBase = resolver.base(for: s, in: base)
                let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                var sub = Evaluated()
                if validate(instance, schema: s, base: childBase, refBase: base, depth: depth, evaluated: &sub, dynamicScope: childScope, validationEnabled: validationEnabled) {
                    count += 1
                    evaluated.merge(sub)
                }
            }
            if count != 1 { return false }
        }
        if let not = schema["not"] {
            // `not` validates against a throwaway copy and discards the
            // evaluated state: it never contributes to `unevaluated*`.
            let childBase = resolver.base(for: not, in: base)
            let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
            var sub = Evaluated()
            if validate(instance, schema: not, base: childBase, refBase: base, depth: depth, evaluated: &sub, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
        }
        if let ifSchema = schema["if"] {
            let ifBase = resolver.base(for: ifSchema, in: base)
            let ifScope = ifBase == base ? dynamicScope : dynamicScope + [ifBase]
            var ifSub = Evaluated()
            let ifValid = validate(instance, schema: ifSchema, base: ifBase, refBase: base, depth: depth, evaluated: &ifSub, dynamicScope: ifScope, validationEnabled: validationEnabled)
            // `if` contributes to the evaluated set only when it validates
            // successfully; a failed `if` does not mark its applicators as
            // evaluated.
            if ifValid {
                evaluated.merge(ifSub)
                if let then = schema["then"] {
                    let thenBase = resolver.base(for: then, in: base)
                    let thenScope = thenBase == base ? dynamicScope : dynamicScope + [thenBase]
                    var thenSub = Evaluated()
                    if !validate(instance, schema: then, base: thenBase, refBase: base, depth: depth, evaluated: &thenSub, dynamicScope: thenScope, validationEnabled: validationEnabled) { return false }
                    evaluated.merge(thenSub)
                }
            } else if let elseSchema = schema["else"] {
                let elseBase = resolver.base(for: elseSchema, in: base)
                let elseScope = elseBase == base ? dynamicScope : dynamicScope + [elseBase]
                var elseSub = Evaluated()
                if !validate(instance, schema: elseSchema, base: elseBase, refBase: base, depth: depth, evaluated: &elseSub, dynamicScope: elseScope, validationEnabled: validationEnabled) { return false }
                evaluated.merge(elseSub)
            }
        }

        // Applicators for objects.
        if case .object = instance {
            if let properties = schema["properties"], case .object(let props) = properties {
                for (key, propSchema) in props {
                    if let value = instance[key] {
                        evaluated.properties.insert(ScalarKey(key))
                        let childBase = resolver.base(for: propSchema, in: base)
                        let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                        var childEval = Evaluated()
                        if !validate(value, schema: propSchema, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                    }
                }
            }
            if let patternProperties = schema["patternProperties"], case .object(let pprops) = patternProperties {
                for (pattern, propSchema) in pprops {
                    guard let regex = limits.compile(pattern, box: box) else { return false }
                    for key in instance.keys {
                        if matches(regex, key) {
                            if let value = instance[key] {
                                evaluated.properties.insert(ScalarKey(key))
                                let childBase = resolver.base(for: propSchema, in: base)
                                let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                                var childEval = Evaluated()
                                if !validate(value, schema: propSchema, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                            }
                        }
                    }
                }
            }
            if let additionalProperties = schema["additionalProperties"] {
                let matched = objectKeysMatched(instance, schema: schema, base: base)
                for key in instance.keys where !matched.contains(ScalarKey(key)) {
                    if let value = instance[key] {
                        // `additionalProperties` evaluates the key it applies
                        // to (whether boolean or schema form), so it is not
                        // "unevaluated".
                        evaluated.properties.insert(ScalarKey(key))
                        switch additionalProperties {
                        case .bool(let b):
                            if !b { return false }
                        case .object:
                            let childBase = resolver.base(for: additionalProperties, in: base)
                            let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                            var childEval = Evaluated()
                            if !validate(value, schema: additionalProperties, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                        default:
                            break
                        }
                    }
                }
            }
            if let propertyNames = schema["propertyNames"] {
                for key in instance.keys {
                    let childBase = resolver.base(for: propertyNames, in: base)
                    let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                    var childEval = Evaluated()
                    if !validate(JSONValue.string(key), schema: propertyNames, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                }
            }
            if validationEnabled, let dependentRequired = schema["dependentRequired"], case .object(let deps) = dependentRequired {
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
                        // `dependentSchemas` applies to the same instance, so
                        // its applicators mark the same keys.
                        let childBase = resolver.base(for: depSchema, in: base)
                        let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                        if !validate(instance, schema: depSchema, base: childBase, refBase: base, depth: depth, evaluated: &evaluated, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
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
                        let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                        if !validate(instance, schema: dep, base: childBase, refBase: base, depth: depth, evaluated: &evaluated, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                    case .array(let requiredProps):
                        for rp in requiredProps {
                            if case .string(let r) = rp, instance[r] == nil { return false }
                        }
                    case .bool(let b):
                        // Boolean subschema dependency: `false` makes the
                        // instance invalid when the property is present.
                        if !b { return false }
                    default:
                        break
                    }
                }
            }
            // `unevaluatedProperties`: every property key not marked evaluated
            // by a sibling applicator must validate against this schema. The
            // keys it validates are themselves marked evaluated, so a nested
            // `unevaluatedProperties` can cover them for an outer one.
            if let unevaluatedProperties = schema["unevaluatedProperties"] {
                for key in instance.keys where !evaluated.properties.contains(ScalarKey(key)) {
                    if let value = instance[key] {
                        evaluated.properties.insert(ScalarKey(key))
                        switch unevaluatedProperties {
                        case .bool(let b):
                            if !b { return false }
                        case .object:
                            let childBase = resolver.base(for: unevaluatedProperties, in: base)
                            let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                            var childEval = Evaluated()
                            if !validate(value, schema: unevaluatedProperties, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                        default:
                            break
                        }
                    }
                }
            }
        }

        // Applicators for arrays.
        if case .array(let elements) = instance {
            switch dialect {
            case .draft07:
                // draft-07 `items` is either a single schema (applied to all
                // elements) or a tuple array (each element validated against
                // the corresponding entry). `additionalItems` applies to the
                // elements beyond the tuple, or to all when there is no tuple.
                if let items = schema["items"] {
                    switch items {
                    case .array(let tuple):
                        for (i, element) in elements.enumerated() where i < tuple.count {
                            evaluated.items.insert(i)
                            let childBase = resolver.base(for: tuple[i], in: base)
                            let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                            var childEval = Evaluated()
                            if !validate(element, schema: tuple[i], base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                        }
                        if let additionalItems = schema["additionalItems"] {
                            for (i, element) in elements.enumerated() where i >= tuple.count {
                                switch additionalItems {
                                case .bool(let b):
                                    if !b { return false }
                                    evaluated.items.insert(i)
                                case .object:
                                    evaluated.items.insert(i)
                                    let childBase = resolver.base(for: additionalItems, in: base)
                                    let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                                    var childEval = Evaluated()
                                    if !validate(element, schema: additionalItems, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                                default:
                                    break
                                }
                            }
                        }
                    default:
                        // Single schema: applies to ALL items.
                        for (i, element) in elements.enumerated() {
                            evaluated.items.insert(i)
                            let childBase = resolver.base(for: items, in: base)
                            let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                            var childEval = Evaluated()
                            if !validate(element, schema: items, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                        }
                    }
                }
            case .v2019_09:
                // In 2019-09, `items` can be an array (tuple) or a single
                // schema. `additionalItems` applies to items beyond the tuple
                // and marks them evaluated.
                if let items = schema["items"] {
                    switch items {
                    case .array(let tuple):
                        // Tuple validation: each element validated against
                        // the corresponding tuple entry.
                        for (i, element) in elements.enumerated() where i < tuple.count {
                            evaluated.items.insert(i)
                            let childBase = resolver.base(for: tuple[i], in: base)
                            let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                            var childEval = Evaluated()
                            if !validate(element, schema: tuple[i], base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                        }
                        // `additionalItems` applies to items beyond the tuple.
                        if let additionalItems = schema["additionalItems"] {
                            for (i, element) in elements.enumerated() where i >= tuple.count {
                                switch additionalItems {
                                case .bool(let b):
                                    if !b { return false }
                                    evaluated.items.insert(i)
                                case .object:
                                    evaluated.items.insert(i)
                                    let childBase = resolver.base(for: additionalItems, in: base)
                                    let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                                    var childEval = Evaluated()
                                    if !validate(element, schema: additionalItems, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                                default:
                                    break
                                }
                            }
                        }
                    default:
                        // Single schema: applies to ALL items.
                        for (i, element) in elements.enumerated() {
                            evaluated.items.insert(i)
                            let childBase = resolver.base(for: items, in: base)
                            let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                            var childEval = Evaluated()
                            if !validate(element, schema: items, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                        }
                    }
                }
            case .v2020_12:
                if let prefixItems = schema["prefixItems"], case .array(let prefix) = prefixItems {
                    for (i, element) in elements.enumerated() where i < prefix.count {
                        evaluated.items.insert(i)
                        let childBase = resolver.base(for: prefix[i], in: base)
                        let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                        var childEval = Evaluated()
                        if !validate(element, schema: prefix[i], base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                    }
                }
                if let items = schema["items"] {
                    for (i, element) in elements.enumerated() where i >= (prefixCount(schema)) {
                        evaluated.items.insert(i)
                        let childBase = resolver.base(for: items, in: base)
                        let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                        var childEval = Evaluated()
                        if !validate(element, schema: items, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                    }
                }
            }
            if let contains = schema["contains"] {
                // `contains` requires at least `minContains` matching elements
                // (default 1); `maxContains` caps the number of matches.
                // When `contains` validates, the matching indices are
                // considered evaluated (so a sibling `unevaluatedItems` sees
                // them as covered).
                let containsBase = resolver.base(for: contains, in: base)
                let containsScope = containsBase == base ? dynamicScope : dynamicScope + [containsBase]
                var matchingIndices: [Int] = []
                for (i, element) in elements.enumerated() {
                    var childEval = Evaluated()
                    if validate(element, schema: contains, base: containsBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: containsScope, validationEnabled: validationEnabled) {
                        matchingIndices.append(i)
                    }
                }
                // `minContains`/`maxContains` are validation vocabulary; the
                // `contains` matching above is applicator vocabulary and still
                // runs (to feed `unevaluatedItems`). When validation is not
                // active the count constraints are ignored.
                let ok: Bool
                if validationEnabled {
                    let minContains: Double
                    if let mc = schema["minContains"], case .number(let n) = mc {
                        minContains = n.double
                    } else {
                        minContains = 1
                    }
                    ok = Double(matchingIndices.count) >= minContains
                        && (schema["maxContains"].map {
                            if case .number(let n) = $0 { return Double(matchingIndices.count) <= n.double }
                            return true
                        } ?? true)
                } else {
                    ok = true
                }
                if ok {
                    for i in matchingIndices { evaluated.items.insert(i) }
                } else {
                    return false
                }
            }
            if validationEnabled {
                if let minItems = schema["minItems"], case .number(let n) = minItems {
                    if elements.count < n.clampedInt { return false }
                }
                if let maxItems = schema["maxItems"], case .number(let n) = maxItems {
                    if elements.count > n.clampedInt { return false }
                }
                if let uniqueItems = schema["uniqueItems"], case .bool(let b) = uniqueItems, b {
                    if !elementsAreUnique(elements) { return false }
                }
            }
            // `unevaluatedItems`: every item index not marked evaluated by a
            // sibling applicator must validate against this schema. The
            // indices it validates are themselves marked evaluated, so a
            // nested `unevaluatedItems` can cover them for an outer one.
            if let unevaluatedItems = schema["unevaluatedItems"] {
                for (i, element) in elements.enumerated() where !evaluated.items.contains(i) {
                    evaluated.items.insert(i)
                    switch unevaluatedItems {
                    case .bool(let b):
                        if !b { return false }
                    case .object:
                        let childBase = resolver.base(for: unevaluatedItems, in: base)
                        let childScope = childBase == base ? dynamicScope : dynamicScope + [childBase]
                        var childEval = Evaluated()
                        if !validate(element, schema: unevaluatedItems, base: childBase, refBase: base, depth: depth, evaluated: &childEval, dynamicScope: childScope, validationEnabled: validationEnabled) { return false }
                    default:
                        break
                    }
                }
            }
        }

        // `format` belongs to the format-assertion vocabulary, not the
        // validation vocabulary, so it must be checked even when
        // `validationEnabled` is false (e.g. a metaschema that lists only
        // core + format-assertion).
        if validateFormats, let format = schema["format"], case .string(let fmt) = format {
            if case .string(let s) = instance {
                if !Formats.matches(fmt, s) { return false }
            }
        }

        // Scalar validation keywords (validation vocabulary).
        if !validationEnabled { return true }
        return validateScalars(instance, schema: schema, base: base)
    }

    private func prefixCount(_ schema: JSONValue) -> Int {
        if let prefixItems = schema["prefixItems"], case .array(let p) = prefixItems {
            return p.count
        }
        return 0
    }

    /// The set of object keys matched by `properties` or `patternProperties`.
    private func objectKeysMatched(_ instance: JSONValue, schema: JSONValue, base: String) -> Set<ScalarKey> {
        var matched = Set<ScalarKey>()
        if let properties = schema["properties"], case .object(let props) = properties {
            for (key, _) in props { matched.insert(ScalarKey(key)) }
        }
        if let patternProperties = schema["patternProperties"], case .object(let pprops) = patternProperties {
            for (pattern, _) in pprops {
                guard let regex = limits.compile(pattern, box: box) else { continue }
                for key in instance.keys where matches(regex, key) {
                    matched.insert(ScalarKey(key))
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
            if case .object(let entries) = instance, entries.count > n.clampedInt { return false }
        }
        if let minProperties = schema["minProperties"], case .number(let n) = minProperties {
            if case .object(let entries) = instance, entries.count < n.clampedInt { return false }
        }
        if let maxLength = schema["maxLength"], case .number(let n) = maxLength {
            if case .string(let s) = instance, s.unicodeScalars.count > n.clampedInt { return false }
        }
        if let minLength = schema["minLength"], case .number(let n) = minLength {
            if case .string(let s) = instance, s.unicodeScalars.count < n.clampedInt { return false }
        }
        if let pattern = schema["pattern"], case .string(let p) = pattern {
            if case .string(let s) = instance {
                guard let regex = limits.compile(p, box: box) else { return false }
                if !matches(regex, s) { return false }
            }
        }
        if case .number(let num) = instance {
            if let maximum = schema["maximum"], case .number(let m) = maximum {
                if num.compared(to: m) > 0 { return false }
            }
            if let minimum = schema["minimum"], case .number(let m) = minimum {
                if num.compared(to: m) < 0 { return false }
            }
            if let exclusiveMaximum = schema["exclusiveMaximum"] {
                if case .number(let m) = exclusiveMaximum, num.compared(to: m) >= 0 { return false }
            }
            if let exclusiveMinimum = schema["exclusiveMinimum"] {
                if case .number(let m) = exclusiveMinimum, num.compared(to: m) <= 0 { return false }
            }
            if let multipleOf = schema["multipleOf"], case .number(let m) = multipleOf {
                if m.double != 0, let exact = num.isExactMultiple(of: m) {
                    if !exact { return false }
                } else if m.double != 0 {
                    let quotient = num.double / m.double
                    // Overflow to infinity means the true quotient is not
                    // representable; the spec's test expects invalid.
                    if !quotient.isFinite { return false }
                    // Only reached for operands too large for the exact check.
                    if (quotient - quotient.rounded()).magnitude > 1e-9 * max(1, quotient.magnitude) { return false }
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
        var seen = Set<JSONValue>()
        seen.reserveCapacity(elements.count)
        for e in elements where !seen.insert(e).inserted { return false }
        return true
    }

    /// Whether `regex` matches anywhere in `string`.
    private func matches(_ regex: NSRegularExpression, _ string: String) -> Bool {
        limits.match(regex, string, box: box) ?? false
    }
}
