import Foundation

/// The parts of an instance that the keywords at one schema node evaluated.
/// `unevaluatedProperties` and `unevaluatedItems` apply to the rest.
struct Evaluated {
    var properties: Set<ScalarKey> = []
    var items: Set<Int> = []

    mutating func merge(_ other: Evaluated) {
        properties.formUnion(other.properties)
        items.formUnion(other.items)
    }
}

/// Where a schema node sits: what its references resolve against.
final class SchemaScope {
    /// The base URI of the resource that contains the node.
    let base: String
    /// The base URI in effect before the node's own `$id` was applied. A
    /// `$ref` next to an `$id` resolves its document part against this one.
    let refBase: String
    /// The base URIs of the resources on the evaluation path, outermost
    /// first; the last one is `base`. `$dynamicRef` and `$recursiveRef` use
    /// it.
    let dynamicScope: [String]
    /// The dialect of the resource.
    let dialect: SchemaDialect
    /// How many subschemas and references lead here.
    let depth: Int
    /// Whether this node, or one that applies it to the same instance, has
    /// an `unevaluated*` keyword and so needs to know what was evaluated.
    var tracksEvaluated = false

    /// The scope of the root schema.
    init(base: String, dialect: SchemaDialect) {
        self.base = base
        refBase = base
        dynamicScope = [base]
        self.dialect = dialect
        depth = 0
    }

    /// The scope of a node reached from `parent`, in the resource `base`.
    init(from parent: SchemaScope, base: String, refBase: String, resolver: SchemaResolver, tracksEvaluated: Bool) {
        self.base = base
        self.refBase = refBase
        let isSameResource = base == parent.base
        dynamicScope = isSameResource ? parent.dynamicScope : parent.dynamicScope + [base]
        dialect = isSameResource ? parent.dialect : resolver.dialect(at: base) ?? parent.dialect
        depth = parent.depth + 1
        self.tracksEvaluated = tracksEvaluated
    }
}

/// The outcome of applying one schema node to one instance value.
///
/// Every keyword reports its failures here. When the evaluation collects
/// output, errors and child results are kept; otherwise only `valid` is, and
/// a keyword may stop at the first failure (`isDone`).
///
/// This and `SchemaScope` are classes to keep the stack frames of the
/// recursion small: a schema may nest `ValidationLimits.maxDepth` deep.
final class Outcome {
    let collecting: Bool
    /// JSON pointer to the instance value; kept only when collecting.
    let path: String
    private(set) var valid = true
    private(set) var errors: [ValidationError] = []
    private(set) var children: [ValidationChild] = []
    var evaluated = Evaluated()

    init(collecting: Bool, path: String) {
        self.collecting = collecting
        self.path = path
    }

    /// True once nothing more can change the outcome.
    var isDone: Bool { !valid && !collecting }

    var result: ValidationResult {
        ValidationResult(valid: valid, errors: errors, children: children)
    }

    func fail(_ keyword: String, at path: String? = nil, _ message: @autoclosure () -> String) {
        valid = false
        if collecting {
            errors.append(ValidationError(instancePath: path ?? self.path, keyword: keyword, message: message()))
        }
    }

    /// Records the outcome of a subschema. A required one that failed makes
    /// this node invalid.
    func add(_ child: Outcome, _ keyword: String, label: String = "", required: Bool = true) {
        if required && !child.valid { valid = false }
        if collecting {
            children.append(ValidationChild(
                keyword: keyword, label: label, instancePath: child.path, result: child.result, isRequired: required
            ))
        }
    }
}

/// One validation call.
///
/// The same evaluation produces every output format, so they cannot disagree.
final class Evaluation {
    let resolver: SchemaResolver
    let rootDialect: SchemaDialect
    let validateFormats: Bool
    let limits: ValidationLimits
    let collecting: Bool
    private let box = LimitBox()
    /// Whether the validation vocabulary is active. The root document's
    /// `$schema` decides it (see `SchemaResolver.validationEnabled`).
    private(set) var validationEnabled = true

    /// The first reason why the evaluation could not be completed.
    var failure: ValidationLimitError? { box.failure }

    init(_ validator: Validator, collecting: Bool) {
        resolver = validator.resolver
        rootDialect = validator.dialect
        validateFormats = validator.validateFormats
        limits = validator.limits
        self.collecting = collecting
    }

    func run(_ instance: JSONValue, schema: JSONValue, base: String) -> Outcome {
        validationEnabled = resolver.validationEnabled(root: schema)
        let base = resolver.base(for: schema, in: base)
        return evaluate(instance, schema, SchemaScope(base: base, dialect: rootDialect), path: "")
    }

    // MARK: Subschemas

    /// Applies the subschema `schema` of a node in `scope` to the value that
    /// the node itself applies to.
    func applyInPlace(_ schema: JSONValue, to instance: JSONValue, in scope: SchemaScope, path: String) -> Outcome {
        apply(schema, to: instance, in: scope, path: path, tracksEvaluated: scope.tracksEvaluated)
    }

    /// Applies the subschema `schema` of a node in `scope` to a member of
    /// the node's value.
    func apply(_ schema: JSONValue, to instance: JSONValue, in scope: SchemaScope, path: String, tracksEvaluated: Bool = false) -> Outcome {
        let base = resolver.base(for: schema, in: scope.base, dialect: scope.dialect)
        let child = SchemaScope(from: scope, base: base, refBase: scope.base, resolver: resolver, tracksEvaluated: tracksEvaluated)
        return evaluate(instance, schema, child, path: path)
    }

    /// Applies the schema that a reference resolved to.
    private func follow(_ target: SchemaResolver.Node?, _ keyword: String, _ ref: String,
                        _ instance: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        guard let target else {
            box.record(.unresolvedReference(ref))
            outcome.fail(keyword, "unresolvable reference \(ref)")
            return
        }
        let child = SchemaScope(from: scope, base: target.base, refBase: target.base, resolver: resolver, tracksEvaluated: scope.tracksEvaluated)
        let result = evaluate(instance, target.schema, child, path: outcome.path)
        outcome.add(result, keyword, label: ref)
        // The referenced schema applies to the same instance.
        outcome.evaluated.merge(result.evaluated)
    }

    private func evaluate(_ instance: JSONValue, _ schema: JSONValue, _ scope: SchemaScope, path: String) -> Outcome {
        let outcome = Outcome(collecting: collecting, path: path)
        // Nothing can be concluded any more, so don't spend more time.
        if box.failure != nil && !collecting {
            outcome.fail("schema", "validation stopped")
            return outcome
        }
        switch schema {
        case .bool(let allowed):
            if !allowed { outcome.fail("false", "no value is allowed here") }
            return outcome
        case .object:
            break
        default:
            // Not a schema, so nothing to assert.
            return outcome
        }
        guard scope.depth <= limits.maxDepth else {
            box.record(.depthExceeded(limit: limits.maxDepth))
            outcome.fail("depth", "schema nesting deeper than \(limits.maxDepth)")
            return outcome
        }
        if !scope.tracksEvaluated, scope.dialect != .draft07,
           schema["unevaluatedProperties"] != nil || schema["unevaluatedItems"] != nil {
            scope.tracksEvaluated = true
        }
        if applyReferences(instance, schema, scope, outcome) { return outcome }
        if outcome.isDone { return outcome }
        // Cheap assertions first: they often settle the matter.
        if validationEnabled { assertScalars(instance, schema, outcome) }
        if outcome.isDone { return outcome }
        assertFormat(instance, schema, outcome)
        if outcome.isDone { return outcome }
        applyComposition(instance, schema, scope, outcome)
        if outcome.isDone { return outcome }
        if case .object(let entries) = instance {
            applyToObject(ObjectView(entries), instance, schema, scope, outcome)
        } else if case .array(let elements) = instance {
            applyToArray(elements, schema, scope, outcome)
        }
        return outcome
    }

    /// Applies `$ref` and its relatives. Returns true when the reference
    /// excludes every other keyword (draft-07 `$ref`).
    private func applyReferences(_ instance: JSONValue, _ schema: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) -> Bool {
        if case .string(let ref)? = schema["$ref"] {
            // A fragment-only reference points into the node's own resource;
            // any other one resolves against the base outside its `$id`.
            let base = ref.isEmpty || ref.hasPrefix("#") ? scope.base : scope.refBase
            follow(resolver.resolve(ref, against: base), "$ref", ref, instance, scope, outcome)
            if scope.dialect.refIsExclusive { return true }
        }
        if scope.dialect == .v2020_12, case .string(let ref)? = schema["$dynamicRef"], !outcome.isDone {
            let target = resolver.resolveDynamic(ref, against: scope.base, dynamicScope: scope.dynamicScope)
            follow(target, "$dynamicRef", ref, instance, scope, outcome)
        }
        if scope.dialect == .v2019_09, case .string(let ref)? = schema["$recursiveRef"], !outcome.isDone {
            let target = resolver.resolveRecursive(ref, against: scope.base, dynamicScope: scope.dynamicScope)
            follow(target, "$recursiveRef", ref, instance, scope, outcome)
        }
        return false
    }

    // MARK: Composition

    /// Applies the keywords whose subschemas see the same instance.
    ///
    /// Each subschema starts with nothing evaluated, so an `unevaluated*`
    /// inside one branch cannot see what another branch evaluated. What the
    /// matching branches evaluated then counts at this node.
    private func applyComposition(_ instance: JSONValue, _ schema: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        if case .array(let schemas)? = schema["allOf"] {
            for (i, subschema) in schemas.enumerated() {
                applyRequired(subschema, "allOf", label: String(i), instance, scope, outcome)
                if outcome.isDone { return }
            }
        }
        for keyword in ["anyOf", "oneOf"] {
            guard case .array(let schemas)? = schema[keyword] else { continue }
            applyAlternatives(schemas, keyword, instance, scope, outcome)
            if outcome.isDone { return }
        }
        if let not = schema["not"] {
            if applyTest(not, "not", instance, scope, outcome).valid {
                outcome.fail("not", "must not be valid against the not schema")
            }
            if outcome.isDone { return }
        }
        if let condition = schema["if"] {
            let test = applyTest(condition, "if", instance, scope, outcome)
            if test.valid { outcome.evaluated.merge(test.evaluated) }
            let keyword = test.valid ? "then" : "else"
            if let consequence = schema[keyword] {
                applyRequired(consequence, keyword, label: "", instance, scope, outcome)
            }
        }
    }

    // Each of these is kept out of its caller's stack frame.

    @inline(never)
    private func applyRequired(_ subschema: JSONValue, _ keyword: String, label: String,
                               _ instance: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        let child = applyInPlace(subschema, to: instance, in: scope, path: outcome.path)
        outcome.add(child, keyword, label: label)
        outcome.evaluated.merge(child.evaluated)
    }

    /// Applies a subschema that may fail.
    @inline(never)
    private func applyTest(_ subschema: JSONValue, _ keyword: String, _ instance: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) -> Outcome {
        let child = applyInPlace(subschema, to: instance, in: scope, path: outcome.path)
        outcome.add(child, keyword, required: false)
        return child
    }

    @inline(never)
    private func applyAlternatives(_ schemas: [JSONValue], _ keyword: String, _ instance: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        let branches = schemas.map { applyInPlace($0, to: instance, in: scope, path: outcome.path) }
        let matching = branches.filter(\.valid)
        // Why each branch failed only matters when none matched.
        for (i, branch) in branches.enumerated() {
            outcome.add(branch, keyword, label: String(i), required: matching.isEmpty)
        }
        for branch in matching { outcome.evaluated.merge(branch.evaluated) }
        if matching.isEmpty {
            outcome.fail(keyword, "does not match any of the \(keyword) schemas")
        } else if keyword == "oneOf" && matching.count > 1 {
            outcome.fail(keyword, "matches \(matching.count) of the oneOf schemas (expected exactly 1)")
        }
    }

    // MARK: Regular expressions

    /// Whether `pattern` matches `string`; nil when that cannot be decided,
    /// which also records why.
    func matches(_ pattern: String, _ string: String) -> Bool? {
        guard let regex = limits.compile(pattern, box: box) else { return nil }
        return limits.match(regex, string, box: box)
    }

    /// The JSON pointer to a member of the value at `path`, built only when
    /// it will be reported.
    func pointer(_ path: String, _ token: String) -> String {
        guard collecting else { return "" }
        return path + "/" + token.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1")
    }
}

/// An object's distinct members, with lookup by key that stays fast for
/// large objects. The last of a repeated key wins, as in `JSONValue`.
struct ObjectView {
    let members: [(key: String, value: JSONValue)]
    /// Where each key is. Nil for a small object, which is searched faster
    /// than it is indexed.
    private let index: [ScalarKey: Int]?

    init(_ entries: [(String, JSONValue)]) {
        if entries.count <= 8 {
            var members: [(key: String, value: JSONValue)] = []
            members.reserveCapacity(entries.count)
            for (key, value) in entries {
                if let i = members.firstIndex(where: { Self.isSame($0.key, key) }) {
                    members[i].value = value
                } else {
                    members.append((key, value))
                }
            }
            self.members = members
            index = nil
            return
        }
        var members: [(key: String, value: JSONValue)] = []
        members.reserveCapacity(entries.count)
        var index: [ScalarKey: Int] = [:]
        index.reserveCapacity(entries.count)
        for (key, value) in entries {
            if let i = index[ScalarKey(key)] {
                members[i].value = value
            } else {
                index[ScalarKey(key)] = members.count
                members.append((key, value))
            }
        }
        self.members = members
        self.index = index
    }

    private static func isSame(_ a: String, _ b: String) -> Bool {
        a == b && a.utf8.elementsEqual(b.utf8)
    }

    subscript(key: String) -> JSONValue? {
        if let index { return index[ScalarKey(key)].map { members[$0].value } }
        return members.first { Self.isSame($0.key, key) }?.value
    }
}
