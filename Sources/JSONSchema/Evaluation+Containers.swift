/// The keywords that apply to the members of objects and arrays.
extension Evaluation {
    // MARK: Objects

    @inline(never)
    func applyToObject(_ object: ObjectView, _ instance: JSONValue, _ schema: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        applyProperties(object, schema, scope, outcome)
        if outcome.isDone { return }
        if let propertyNames = schema["propertyNames"] {
            for (key, _) in object.members {
                applyMember(propertyNames, "propertyNames", label: key, key, .string(key), scope, outcome)
                if outcome.isDone { return }
            }
        }
        applyDependencies(object, instance, schema, scope, outcome)
        if outcome.isDone { return }
        guard scope.dialect != .draft07, let unevaluated = schema["unevaluatedProperties"] else { return }
        for (key, value) in object.members where !outcome.evaluated.properties.contains(ScalarKey(key)) {
            applyRest(unevaluated, "unevaluatedProperties", key, value, scope, outcome)
            outcome.evaluated.properties.insert(ScalarKey(key))
            if outcome.isDone { return }
        }
    }

    /// Applies a subschema to the member `key`. Like the other helpers that
    /// recurse, it is kept out of its caller's stack frame.
    @inline(never)
    private func applyMember(_ subschema: JSONValue, _ keyword: String, label: String, _ key: String, _ value: JSONValue,
                             _ scope: SchemaScope, _ outcome: Outcome) {
        let child = apply(subschema, to: value, in: scope, path: pointer(outcome.path, key))
        outcome.add(child, keyword, label: label)
    }

    /// `properties`, `patternProperties` and `additionalProperties`.
    @inline(never)
    private func applyProperties(_ object: ObjectView, _ schema: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        let additional = schema["additionalProperties"]
        // Which properties were matched only matters to the keywords for the
        // others.
        let tracks = additional != nil || scope.tracksEvaluated
        var matched = Set<ScalarKey>()
        if case .object(let properties)? = schema["properties"] {
            for (key, subschema) in properties {
                guard let value = object[key] else { continue }
                if tracks { matched.insert(ScalarKey(key)) }
                applyMember(subschema, "properties", label: key, key, value, scope, outcome)
                if outcome.isDone { return }
            }
        }
        if case .object(let patterns)? = schema["patternProperties"] {
            for (pattern, subschema) in patterns {
                // The empty string stands in for the names of an empty object,
                // so that an unusable pattern is always reported.
                guard matches(pattern, "") != nil else {
                    outcome.fail("patternProperties", failure?.description ?? "cannot apply the pattern")
                    if outcome.isDone { return }
                    continue
                }
                for (key, value) in object.members {
                    guard let isMatch = matches(pattern, key) else {
                        outcome.fail("patternProperties", failure?.description ?? "cannot apply the pattern")
                        break
                    }
                    guard isMatch else { continue }
                    if tracks { matched.insert(ScalarKey(key)) }
                    applyMember(subschema, "patternProperties", label: pattern, key, value, scope, outcome)
                    if outcome.isDone { return }
                }
                if outcome.isDone { return }
            }
        }
        if let additional {
            for (key, value) in object.members where !matched.contains(ScalarKey(key)) {
                matched.insert(ScalarKey(key))
                applyRest(additional, "additionalProperties", key, value, scope, outcome)
                if outcome.isDone { return }
            }
        }
        if scope.tracksEvaluated { outcome.evaluated.properties.formUnion(matched) }
    }

    /// Applies a keyword for "every other property" to one of them. `false`
    /// is reported as an error of the object, which is where the key is.
    private func applyRest(_ subschema: JSONValue, _ keyword: String, _ key: String, _ value: JSONValue,
                           _ scope: SchemaScope, _ outcome: Outcome) {
        let path = pointer(outcome.path, key)
        if case .bool(let allowed) = subschema {
            if !allowed { outcome.fail(keyword, at: path, "property '\(key)' is not allowed") }
        } else {
            applyMember(subschema, keyword, label: key, key, value, scope, outcome)
        }
    }

    /// `dependentRequired`, `dependentSchemas` and the older `dependencies`.
    @inline(never)
    private func applyDependencies(_ object: ObjectView, _ instance: JSONValue, _ schema: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        for keyword in ["dependentRequired", "dependentSchemas", "dependencies"] {
            if keyword != "dependencies" && scope.dialect == .draft07 { continue }
            guard case .object(let dependencies)? = schema[keyword] else { continue }
            for (key, dependency) in dependencies where object[key] != nil {
                if case .array(let required) = dependency {
                    guard validationEnabled, keyword != "dependentSchemas" else { continue }
                    for case .string(let name) in required where object[name] == nil {
                        outcome.fail(keyword, "property '\(key)' requires '\(name)'")
                    }
                } else if keyword != "dependentRequired" {
                    let child = applyInPlace(dependency, to: instance, in: scope, path: outcome.path)
                    outcome.add(child, keyword, label: key)
                    outcome.evaluated.merge(child.evaluated)
                }
                if outcome.isDone { return }
            }
        }
    }

    // MARK: Arrays

    @inline(never)
    func applyToArray(_ elements: [JSONValue], _ schema: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        // 2020-12 calls the tuple form `prefixItems` and the rest `items`;
        // the earlier dialects call them `items` and `additionalItems`.
        let isCurrent = scope.dialect == .v2020_12
        let tupleKeyword = isCurrent ? "prefixItems" : "items"
        let restKeyword = isCurrent ? "items" : "additionalItems"
        var next = 0
        if case .array(let tuple)? = schema[tupleKeyword] {
            next = min(tuple.count, elements.count)
            for i in 0..<next {
                applyItem(tuple[i], tupleKeyword, i, elements[i], scope, outcome)
                if outcome.isDone { return }
            }
            if let rest = schema[restKeyword] {
                applyItems(rest, restKeyword, next, elements, scope, outcome)
                next = elements.count
            }
        } else if let items = schema["items"] {
            applyItems(items, "items", 0, elements, scope, outcome)
            next = elements.count
        }
        if outcome.isDone { return }
        if scope.tracksEvaluated { outcome.evaluated.items.formUnion(0..<next) }

        if let contains = schema["contains"] {
            applyContains(contains, elements, schema, scope, outcome)
            if outcome.isDone { return }
        }
        guard scope.dialect != .draft07, let unevaluated = schema["unevaluatedItems"] else { return }
        for (i, element) in elements.enumerated() where !outcome.evaluated.items.contains(i) {
            applyItem(unevaluated, "unevaluatedItems", i, element, scope, outcome)
            if outcome.isDone { return }
        }
        outcome.evaluated.items.formUnion(elements.indices)
    }

    private func applyItems(_ subschema: JSONValue, _ keyword: String, _ start: Int, _ elements: [JSONValue],
                            _ scope: SchemaScope, _ outcome: Outcome) {
        for i in start..<elements.count {
            applyItem(subschema, keyword, i, elements[i], scope, outcome)
            if outcome.isDone { return }
        }
    }

    @inline(never)
    private func applyItem(_ subschema: JSONValue, _ keyword: String, _ i: Int, _ element: JSONValue,
                           _ scope: SchemaScope, _ outcome: Outcome) {
        let path = pointer(outcome.path, String(i))
        if case .bool(let allowed) = subschema {
            if !allowed { outcome.fail(keyword, at: path, "item at index \(i) is not allowed") }
        } else {
            outcome.add(apply(subschema, to: element, in: scope, path: path), keyword, label: String(i))
        }
    }

    /// `contains` with `minContains` and `maxContains`.
    ///
    /// The counts belong to the validation vocabulary; without it, `contains`
    /// only marks the matching items as evaluated.
    @inline(never)
    private func applyContains(_ contains: JSONValue, _ elements: [JSONValue], _ schema: JSONValue, _ scope: SchemaScope, _ outcome: Outcome) {
        let results = elements.enumerated().map { i, element in
            apply(contains, to: element, in: scope, path: pointer(outcome.path, String(i)))
        }
        let matching = results.indices.filter { results[$0].valid }
        var minimum = 1
        var maximum = Int.max
        if scope.dialect != .draft07 {
            if case .number(let n)? = schema["minContains"] { minimum = n.clampedInt }
            if case .number(let n)? = schema["maxContains"] { maximum = n.clampedInt }
        }
        let tooFew = validationEnabled && matching.count < minimum
        for (i, result) in results.enumerated() {
            outcome.add(result, "contains", label: String(i), required: tooFew)
        }
        if tooFew {
            outcome.fail("contains", "\(matching.count) items match the contains schema, min \(minimum)")
        } else if validationEnabled && matching.count > maximum {
            outcome.fail("maxContains", "\(matching.count) items match the contains schema, max \(maximum)")
        }
        // Only 2020-12 counts them as evaluated.
        if scope.tracksEvaluated && scope.dialect == .v2020_12 { outcome.evaluated.items.formUnion(matching) }
    }
}
