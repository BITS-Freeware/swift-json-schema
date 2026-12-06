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
    /// The dialect, which decides which keyword changes the base URI.
    private let dialect: SchemaDialect

    public init(root: JSONValue, external: [String: JSONValue] = [:], dialect: SchemaDialect) {
        self.dialect = dialect
        register(root: root, initialBase: Self.defaultBase)
        for (uri, schema) in external {
            register(root: schema, initialBase: uri)
        }
    }

    /// The base URI in effect at the root of `schema`.
    ///
    /// If `schema` has the dialect's id keyword, that is the base; otherwise
    /// the caller's base. A fragment-only id (e.g. `#foo`) does not change the
    /// document base; it registers the node as an anchor in the current
    /// document, so the base stays `currentBase`.
    public func base(for schema: JSONValue, in currentBase: String) -> String {
        for kw in dialect.idKeywords {
            if let id = schema[kw], case .string(let s) = id {
                if s.hasPrefix("#") { return currentBase }
                return resolveURI(s, against: currentBase)
            }
        }
        return currentBase
    }

    /// The anchor name established by a fragment-only id (e.g. `#foo`), or
    /// nil if the schema does not carry one.
    func fragmentAnchor(of schema: JSONValue) -> String? {
        for kw in dialect.idKeywords {
            if let id = schema[kw], case .string(let s) = id, s.hasPrefix("#"), s.count > 1 {
                return String(s.dropFirst())
            }
        }
        return nil
    }

    /// Resolves `ref` against `base` and returns the target schema node.
    /// Returns nil if the reference cannot be resolved.
    public func resolve(_ ref: String, against base: String) -> Node? {
        // Split the ref into a document part and a fragment at the first "#".
        let hashIndex = ref.firstIndex(of: "#")
        let (docPart, fragment): (String, String)
        if let hi = hashIndex {
            docPart = String(ref[..<hi])
            fragment = String(ref[ref.index(after: hi)...])
        } else {
            docPart = ref
            fragment = ""
        }
        // The base URI of the referenced document. An empty docPart means the
        // current document, whose base is `base`.
        let docBase: String
        if docPart.isEmpty {
            docBase = base
        } else {
            docBase = resolveURI(docPart, against: base)
        }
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
        let hashIndex = ref.firstIndex(of: "#")
        let (docPart, fragment): (String, String)
        if let hi = hashIndex {
            docPart = String(ref[..<hi])
            fragment = String(ref[ref.index(after: hi)...])
        } else {
            docPart = ref
            fragment = ""
        }
        let docBase: String
        if docPart.isEmpty {
            docBase = base
        } else {
            docBase = resolveURI(docPart, against: base)
        }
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
        let hashIndex = ref.firstIndex(of: "#")
        let (docPart, fragment): (String, String)
        if let hi = hashIndex {
            docPart = String(ref[..<hi])
            fragment = String(ref[ref.index(after: hi)...])
        } else {
            docPart = ref
            fragment = ""
        }
        let docBase: String
        if docPart.isEmpty {
            docBase = base
        } else {
            docBase = resolveURI(docPart, against: base)
        }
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

    private mutating func register(root: JSONValue, initialBase: String) {
        let nodeBase = base(for: root, in: initialBase)
        let node = Node(schema: root, base: nodeBase)
        baseToNode[nodeBase] = node
        // Also register the loaded URI so $refs to it resolve to this document.
        // The node's base is nodeBase (after applying the root's own id), so
        // nested $refs resolve against the correct base.
        if nodeBase != initialBase {
            baseToNode[initialBase] = node
        }
        if let anchor = root["$anchor"], case .string(let name) = anchor {
            anchors[nodeBase, default: [:]][name] = node
        }
        if let name = fragmentAnchor(of: root) {
            anchors[nodeBase, default: [:]][name] = node
        }
        if let anchor = root["$dynamicAnchor"], case .string(let name) = anchor {
            dynamicAnchors[nodeBase, default: [:]][name] = node
        }
        if let recursive = root["$recursiveAnchor"], case .bool(true) = recursive {
            recursiveAnchors[nodeBase] = node
        }
        walkChildren(root, currentBase: nodeBase)
    }

    /// Recurses into `schema`'s children. A child that carries the dialect's
    /// id keyword establishes a new base; only such children (and the root)
    /// are recorded in `baseToNode`, so a base URI always maps to the node
    /// that *establishes* it, not to every node that happens to inherit it.
    private mutating func walkChildren(_ schema: JSONValue, currentBase: String) {
        switch schema {
        case .object(let entries):
            for (_, value) in entries {
                let nodeBase = base(for: value, in: currentBase)
                let node = Node(schema: value, base: nodeBase)
                if nodeBase != currentBase {
                    baseToNode[nodeBase] = node
                }
                if let anchor = value["$anchor"], case .string(let name) = anchor {
                    anchors[nodeBase, default: [:]][name] = node
                }
                if let name = fragmentAnchor(of: value) {
                    anchors[nodeBase, default: [:]][name] = node
                }
                if let anchor = value["$dynamicAnchor"], case .string(let name) = anchor {
                    dynamicAnchors[nodeBase, default: [:]][name] = node
                }
                if let recursive = value["$recursiveAnchor"], case .bool(true) = recursive {
                    recursiveAnchors[nodeBase] = node
                }
                walkChildren(value, currentBase: nodeBase)
            }
        case .array(let elements):
            for element in elements {
                let nodeBase = base(for: element, in: currentBase)
                let node = Node(schema: element, base: nodeBase)
                if nodeBase != currentBase {
                    baseToNode[nodeBase] = node
                }
                if let anchor = element["$anchor"], case .string(let name) = anchor {
                    anchors[nodeBase, default: [:]][name] = node
                }
                if let name = fragmentAnchor(of: element) {
                    anchors[nodeBase, default: [:]][name] = node
                }
                if let anchor = element["$dynamicAnchor"], case .string(let name) = anchor {
                    dynamicAnchors[nodeBase, default: [:]][name] = node
                }
                if let recursive = element["$recursiveAnchor"], case .bool(true) = recursive {
                    recursiveAnchors[nodeBase] = node
                }
                walkChildren(element, currentBase: nodeBase)
            }
        default:
            break
        }
    }

    private func pointer(_ doc: Node, fragment: String) -> Node? {
        var current = doc
        // JSON pointer tokens may be empty (RFC 6901); percent-encoding is
        // decoded before the RFC 6901 ~0/~1 unescaping.
        let tokens = String(fragment.dropFirst()).split(separator: "/", omittingEmptySubsequences: false)
        for raw in tokens {
            let rawString = String(raw)
            let percentDecoded = rawString.removingPercentEncoding ?? rawString
            let token = percentDecoded.replacingOccurrences(of: "~1", with: "/")
                .replacingOccurrences(of: "~0", with: "~")
            switch current.schema {
            case .object(let entries):
                guard let entry = entries.first(where: { $0.0 == token }) else { return nil }
                current = Node(schema: entry.1, base: base(for: entry.1, in: current.base))
            case .array(let elements):
                guard let i = Int(token), i < elements.count else { return nil }
                current = Node(schema: elements[i], base: base(for: elements[i], in: current.base))
            default:
                return nil
            }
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

/// Resolves a relative URI reference against a base URI (RFC 3986 §5).
///
/// Handles absolute URIs (any scheme, including `urn:` and `file:`),
/// protocol-relative refs, absolute-path refs, and relative refs resolved
/// against the base's directory with dot-segment removal.
func resolveURI(_ ref: String, against base: String) -> String {
    // A reference with its own scheme is absolute: return it unchanged.
    if hasScheme(ref) { return ref }

    // Split the base into scheme+authority and path.
    let baseParts = splitURI(base)
    let (baseSchemeAuthority, basePath) = baseParts

    // Protocol-relative ref: keep the base's scheme+authority.
    if ref.hasPrefix("//") {
        return baseSchemeAuthority + ref
    }
    // Absolute-path ref: replace the whole path.
    if ref.hasPrefix("/") {
        return baseSchemeAuthority + removeDotSegments(ref)
    }

    // Relative ref: resolve against the base path's directory.
    let dir = baseDirectory(basePath)
    let merged = dir + ref
    return baseSchemeAuthority + removeDotSegments(merged)
}

/// True if `uri` begins with a valid URI scheme (`scheme:`).
private func hasScheme(_ uri: String) -> Bool {
    var i = uri.startIndex
    guard let first = uri.first, first.isLetter else { return false }
    i = uri.index(after: i)
    while i < uri.endIndex {
        let c = uri[i]
        if c == ":" { return true }
        if c.isLetter || c.isNumber || c == "+" || c == "." || c == "-" {
            i = uri.index(after: i)
        } else {
            return false
        }
    }
    return false
}

/// Splits a URI into (scheme+authority, path). The path starts at the first
/// "/" after the authority; if there is none, the path is empty.
private func splitURI(_ uri: String) -> (String, String) {
    // For hierarchical URIs (scheme://authority/path), the authority ends at
    // the first "/" after the "://".
    if let schemeColon = uri.range(of: "://") {
        let afterAuthorityStart = uri.index(after: schemeColon.upperBound)
        if let slash = uri[afterAuthorityStart...].firstIndex(of: "/") {
            let schemeAuthority = String(uri[..<slash])
            let path = String(uri[slash...])
            return (schemeAuthority, path)
        }
        // No path; the whole URI is scheme+authority.
        return (uri, "")
    }
    // Opaque URI (e.g. urn:...) or a bare path: no authority, no path split.
    if uri.contains(":") {
        // Opaque URI with a scheme (urn:, tag:). Treat the whole thing as the
        // base; there is no path to resolve against.
        return (uri, "")
    }
    // No scheme; the whole string is a path.
    return ("", uri)
}

/// The directory portion of a path: everything up to and including the last
/// "/". If the path has no "/", the directory is "/".
private func baseDirectory(_ path: String) -> String {
    guard let lastSlash = path.lastIndex(of: "/") else { return "/" }
    return String(path[...lastSlash])
}

/// Removes dot-segments from a path (RFC 3986 Appendix C).
private func removeDotSegments(_ path: String) -> String {
    var output = ""
    var input = path
    while !input.isEmpty {
        if input.hasPrefix("../") {
            input = String(input.dropFirst(3))
        } else if input.hasPrefix("./") {
            input = String(input.dropFirst(2))
        } else if input.hasPrefix("/./") {
            input = "/" + String(input.dropFirst(3))
        } else if input == "/." {
            input = "/"
        } else if input.hasPrefix("/../") {
            input = "/" + String(input.dropFirst(4))
            if let lastSlash = output.lastIndex(of: "/") {
                output = String(output[..<lastSlash])
            }
        } else if input == ".." {
            input = ""
            if let lastSlash = output.lastIndex(of: "/") {
                output = String(output[..<lastSlash])
            }
        } else {
            if let slash = input.firstIndex(of: "/") {
                output += String(input[...slash])
                input = String(input[input.index(after: slash)...])
            } else {
                output += input
                input = ""
            }
        }
    }
    return output
}
