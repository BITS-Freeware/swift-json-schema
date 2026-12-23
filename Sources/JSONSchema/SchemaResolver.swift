import Foundation

/// Resolves `$ref` strings against a set of documents.
///
/// A document is a schema with a base URI. The root document's base URI is a
/// neutral default; the dialect's id keyword (`$id` or `id`) changes the base
/// for a subtree. The resolver precomputes, for every schema node, the base
/// URI in effect at that node, plus a map from anchor name to schema node.
///
/// This is a pure lookup structure: it does not validate anything.
public struct SchemaResolver: Sendable {
    /// The base URI used for the root document when it has no id keyword.
    /// It is only a lookup key: nothing is ever fetched from it. Pass it as
    /// `base:` when validating a root schema that has no `$id`.
    public static let defaultBase = "http://localhost:1234/"

    /// A schema node with the base URI in effect at that node.
    public struct Node: Sendable {
        public let schema: JSONValue
        public let base: String
    }

    /// Base URI -> the node at which that base takes effect.
    private var baseToNode: [String: Node] = [:]
    /// (base URI, anchor) -> the node carrying that anchor at that base.
    private var anchors: [String: [String: Node]] = [:]
    /// (base URI, dynamic anchor) -> the node carrying that dynamic anchor.
    private var dynamicAnchors: [String: [String: Node]] = [:]
    /// (base URI) -> the node carrying `$recursiveAnchor: true` at that base.
    /// 2019-09 only; at most one such node per resource.
    private var recursiveAnchors: [String: Node] = [:]
    /// Base URI -> the dialect of that resource. A document or an embedded
    /// resource may declare its own with `$schema`.
    private var dialects: [String: SchemaDialect] = [:]
    /// The dialect of the root document.
    private let dialect: SchemaDialect

    public init(root: JSONValue, external: [String: JSONValue] = [:], dialect: SchemaDialect) {
        self.dialect = dialect
        // The root comes last, so that it wins when an external document has
        // the same URI. Its dialect is the caller's choice.
        for (uri, schema) in external {
            register(schema, initialBase: resolveURI(uri, against: Self.defaultBase), dialect: SchemaDialect(of: schema) ?? dialect)
        }
        register(root, initialBase: Self.defaultBase, dialect: dialect)
    }

    /// The base URI in effect at the root of `schema`.
    ///
    /// If `schema` has the dialect's id keyword, that is the base; otherwise
    /// the caller's base. A fragment-only id (e.g. `#foo`) does not change the
    /// document base; it registers the node as an anchor in the current
    /// document, so the base stays `currentBase`.
    public func base(for schema: JSONValue, in currentBase: String) -> String {
        base(for: schema, in: currentBase, dialect: dialects[currentBase] ?? dialect)
    }

    func base(for schema: JSONValue, in currentBase: String, dialect: SchemaDialect) -> String {
        guard let id = identifier(of: schema, dialect: dialect), !id.isEmpty, !id.hasPrefix("#") else { return currentBase }
        return resolveURI(id, against: currentBase)
    }

    private func identifier(of schema: JSONValue, dialect: SchemaDialect) -> String? {
        guard case .object = schema else { return nil }
        for keyword in dialect.idKeywords {
            if case .string(let id)? = schema[keyword] { return id }
        }
        return nil
    }

    /// The dialect of the resource with the base URI `base`.
    func dialect(at base: String) -> SchemaDialect? {
        dialects[base]
    }

    /// Splits a reference into the base URI of the resource it points into
    /// and its fragment, percent-decoded.
    private func split(_ ref: String, against base: String) -> (docBase: String, fragment: String) {
        guard let hash = ref.firstIndex(of: "#") else { return (resolveURI(ref, against: base), "") }
        let document = String(ref[..<hash])
        let fragment = String(ref[ref.index(after: hash)...])
        let isEncoded = fragment.utf8.contains(UInt8(ascii: "%"))
        return (document.isEmpty ? base : resolveURI(document, against: base),
                isEncoded ? fragment.removingPercentEncoding ?? fragment : fragment)
    }

    /// Resolves `ref` against `base` and returns the target schema node.
    /// Returns nil if the reference cannot be resolved.
    public func resolve(_ ref: String, against base: String) -> Node? {
        let (docBase, fragment) = split(ref, against: base)
        guard let doc = baseToNode[docBase] else { return nil }
        if fragment.isEmpty {
            return doc
        }
        if fragment.hasPrefix("/") {
            // JSON pointer.
            return pointer(doc, fragment: fragment)
        }
        // Anchor. A `$ref` may point at either a `$anchor` or a
        // `$dynamicAnchor` (2020-12); the dynamic anchor is the fallback.
        return anchors[docBase]?[fragment] ?? dynamicAnchors[docBase]?[fragment]
    }

    /// Resolves a `$dynamicRef` (2020-12). `dynamicScope` is the ordered list
    /// of base URIs of the schema resources on the current evaluation path,
    /// outermost first (the root resource first, the innermost last).
    ///
    /// - A JSON-pointer fragment resolves like a normal `$ref` (the dynamic
    ///   scope is ignored).
    /// - An anchor fragment resolves to the `$dynamicAnchor` of that name in
    ///   the **outermost** schema resource of the dynamic scope that defines
    ///   it (the spec: "start at the outermost dynamic scope and traverse
    ///   inward, stopping when we find a matching `$dynamicAnchor`"). If no
    ///   dynamic anchor matches, it behaves like a normal `$ref` to an
    ///   `$anchor`.
    /// - A fragmentless ref resolves the document root like a normal `$ref`.
    public func resolveDynamic(_ ref: String, against base: String, dynamicScope: [String]) -> Node? {
        let (docBase, fragment) = split(ref, against: base)
        guard let doc = baseToNode[docBase] else { return nil }
        if fragment.isEmpty {
            return doc
        }
        if fragment.hasPrefix("/") {
            return pointer(doc, fragment: fragment)
        }
        // Anchor fragment: the docBase resource must itself define the
        // matching $dynamicAnchor (the "bookend" rule). If it does, search
        // the dynamic scope outermost-first; the outermost matching
        // $dynamicAnchor wins. If it doesn't, behave like a normal $ref to
        // the $anchor in the docBase resource.
        if dynamicAnchors[docBase]?[fragment] != nil {
            for scopeBase in dynamicScope {
                if let node = dynamicAnchors[scopeBase]?[fragment] {
                    return node
                }
            }
        }
        return anchors[docBase]?[fragment]
    }

    /// Resolves a 2019-09 `$recursiveRef`.
    ///
    /// When the target resource (the one the reference's URI resolves to)
    /// carries `$recursiveAnchor: true`, the reference resolves to the
    /// *nearest* `$recursiveAnchor` node in the dynamic scope (outermost
    /// first); if none is in scope, it resolves to the target resource's own
    /// `$recursiveAnchor` node. This applies both when the fragment is empty
    /// and when it refers to an anchor. Otherwise it behaves like a normal
    /// `$ref`.
    public func resolveRecursive(_ ref: String, against base: String, dynamicScope: [String]) -> Node? {
        let (docBase, fragment) = split(ref, against: base)
        guard let doc = baseToNode[docBase] else { return nil }
        // If the target resource carries a $recursiveAnchor, the reference
        // resolves to the nearest $recursiveAnchor in the dynamic scope.
        // "Nearest" is the outermost (first-pushed) anchor: the dynamic scope
        // is ordered outermost-first, and the spec resolves to the anchor
        // closest to the top of the evaluation stack. If none is in scope,
        // fall back to the target resource's own anchor node.
        if let anchorNode = recursiveAnchors[docBase] {
            for scopeBase in dynamicScope {
                if let node = recursiveAnchors[scopeBase] {
                    return node
                }
            }
            return anchorNode
        }
        if fragment.isEmpty {
            return doc
        }
        if fragment.hasPrefix("/") {
            return pointer(doc, fragment: fragment)
        }
        return anchors[docBase]?[fragment]
    }

    private mutating func register(_ root: JSONValue, initialBase: String, dialect: SchemaDialect) {
        let node = Node(schema: root, base: base(for: root, in: initialBase, dialect: dialect))
        baseToNode[node.base] = node
        dialects[node.base] = dialect
        // Also register the loaded URI, so a reference to it finds this
        // document. The node's base has the root's own id applied, so nested
        // references still resolve against the right one.
        baseToNode[initialBase] = node
        dialects[initialBase] = dialect
        registerAnchors(of: node, dialect: dialect)

        // An explicit stack, so that a deeply nested schema cannot exhaust
        // the thread's.
        var pending = [(schema: root, base: node.base, dialect: dialect)]
        while let next = pending.popLast() {
            for subschema in Self.subschemas(of: next.schema) {
                guard case .object = subschema else { continue }
                let node = Node(schema: subschema, base: base(for: subschema, in: next.base, dialect: next.dialect))
                var dialect = next.dialect
                if node.base != next.base {
                    // A subschema with its own id is a resource, which may be
                    // written in another dialect.
                    dialect = SchemaDialect(of: subschema) ?? dialect
                    baseToNode[node.base] = node
                    dialects[node.base] = dialect
                }
                registerAnchors(of: node, dialect: dialect)
                pending.append((subschema, node.base, dialect))
            }
        }
    }

    /// The direct subschemas of `schema`.
    ///
    /// Only the places where the dialects hold a subschema are searched: an
    /// `$id` or `$anchor` inside `enum`, `const`, `examples` or an unknown
    /// keyword is plain data and identifies nothing.
    private static func subschemas(of schema: JSONValue) -> [JSONValue] {
        guard case .object(let entries) = schema else { return [] }
        return entries.flatMap { keyword, value -> [JSONValue] in
            switch SubschemaKeywords.kind[keyword] {
            case .schema?: return value.elements ?? [value]
            case .list?: return value.elements ?? []
            case .map?:
                guard case .object(let members) = value else { return [] }
                return members.map(\.1)
            case nil: return []
            }
        }
    }

    private mutating func registerAnchors(of node: Node, dialect: SchemaDialect) {
        switch dialect {
        case .draft07:
            if let id = identifier(of: node.schema, dialect: dialect), let hash = id.firstIndex(of: "#") {
                let name = String(id[id.index(after: hash)...])
                if !name.isEmpty { anchors[node.base, default: [:]][name] = node }
            }
        case .v2019_09, .v2020_12:
            if case .string(let name)? = node.schema["$anchor"] {
                anchors[node.base, default: [:]][name] = node
            }
            if dialect == .v2020_12, case .string(let name)? = node.schema["$dynamicAnchor"] {
                dynamicAnchors[node.base, default: [:]][name] = node
            }
            if dialect == .v2019_09, case .bool(true)? = node.schema["$recursiveAnchor"] {
                recursiveAnchors[node.base] = node
            }
        }
    }

    /// Follows a JSON pointer from `document`. `fragment` is already
    /// percent-decoded and starts with "/".
    private func pointer(_ document: Node, fragment: String) -> Node? {
        var current = document
        // JSON pointer tokens may be empty (RFC 6901).
        for raw in fragment.dropFirst().split(separator: "/", omittingEmptySubsequences: false) {
            let token = raw.utf8.contains(UInt8(ascii: "~"))
                ? raw.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~") : String(raw)
            let value: JSONValue
            switch current.schema {
            case .object:
                guard let member = current.schema[token] else { return nil }
                value = member
            case .array(let elements):
                // Digits only: `Int` also reads a sign.
                guard token.utf8.allSatisfy({ (0x30...0x39).contains($0) }),
                      let index = Int(token), index < elements.count else { return nil }
                value = elements[index]
            default:
                return nil
            }
            current = Node(schema: value, base: base(for: value, in: current.base))
        }
        return current
    }

    /// The root node of the document loaded at `uri`, or nil.
    func document(at uri: String) -> Node? {
        baseToNode[uri]
    }

    /// Whether the validation vocabulary is active for a document whose root
    /// is `root`.
    ///
    /// For 2019-09 and 2020-12, the active vocabularies are declared by the
    /// metaschema that the document's `$schema` points to (via its
    /// `$vocabulary` object). If the validation vocabulary is not listed there
    /// (or the metaschema cannot be resolved), validation keywords are
    /// ignored. Draft-07 predates vocabularies and always validates.
    func validationEnabled(root: JSONValue) -> Bool {
        guard let vocabURI = dialect.validationVocabularyURI else { return true }
        guard case .object(let entries) = root,
              let schemaEntry = entries.first(where: { $0.0 == "$schema" }),
              case .string(let schemaURI) = schemaEntry.1 else {
            return true
        }
        let rootBase = base(for: root, in: Self.defaultBase)
        let metaURI = resolveURI(schemaURI, against: rootBase)
        guard case .object(let metaEntries) = document(at: metaURI)?.schema,
              let vocabEntry = metaEntries.first(where: { $0.0 == "$vocabulary" }),
              case .object(let vocabEntries) = vocabEntry.1 else {
            // No $vocabulary in the metaschema: all vocabularies are active.
            return true
        }
        for (uri, enabled) in vocabEntries {
            if uri == vocabURI {
                if case .bool(let b) = enabled { return b }
                return true
            }
        }
        // Validation vocabulary not listed: inactive.
        return false
    }

    /// Whether the format-assertion vocabulary is active for a document whose
    /// root is `root`.
    ///
    /// Returns `false` when the metaschema cannot be resolved: the standard
    /// 2020-12 metaschema is not vendored, so a schema that declares it (the
    /// common case) keeps `format` as an annotation, matching the 2020-12
    /// default. When the metaschema is present and lists the format-assertion
    /// vocabulary in its `$vocabulary` object, `format` is an assertion. The
    /// true/false boolean on that entry is deliberately ignored: per the test
    /// suite, for an implementation that understands the vocabulary the
    /// boolean has no impact on validation behavior, so both the true and
    /// false metaschemas assert `format`.
    public func formatAssertionEnabled(root: JSONValue) -> Bool {
        guard let vocabURI = dialect.formatAssertionVocabularyURI else { return false }
        guard case .object(let entries) = root,
              let schemaEntry = entries.first(where: { $0.0 == "$schema" }),
              case .string(let schemaURI) = schemaEntry.1 else {
            return false
        }
        let rootBase = base(for: root, in: Self.defaultBase)
        let metaURI = resolveURI(schemaURI, against: rootBase)
        guard case .object(let metaEntries) = document(at: metaURI)?.schema,
              let vocabEntry = metaEntries.first(where: { $0.0 == "$vocabulary" }),
              case .object(let vocabEntries) = vocabEntry.1 else {
            return false
        }
        return vocabEntries.contains { $0.0 == vocabURI }
    }
}

/// The keywords that hold subschemas, in any supported dialect.
private enum SubschemaKeywords {
    enum Kind {
        /// One schema (or, for `items`, also a list of them).
        case schema
        /// A list of schemas.
        case list
        /// An object whose values are schemas and whose keys are names.
        case map
    }

    static let kind: [String: Kind] = [
        "additionalItems": .schema, "additionalProperties": .schema, "contains": .schema, "contentSchema": .schema,
        "else": .schema, "if": .schema, "items": .schema, "not": .schema, "propertyNames": .schema,
        "then": .schema, "unevaluatedItems": .schema, "unevaluatedProperties": .schema,
        "allOf": .list, "anyOf": .list, "oneOf": .list, "prefixItems": .list,
        "$defs": .map, "definitions": .map, "dependencies": .map, "dependentSchemas": .map,
        "patternProperties": .map, "properties": .map,
    ]
}
