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
    /// The dialect, which decides which keyword changes the base URI.
    private let dialect: SchemaDialect

    public init(root: JSONValue, external: [String: JSONValue] = [:], dialect: SchemaDialect) {
        self.dialect = dialect
        register(root: root, base: Self.defaultBase)
        for (uri, schema) in external {
            register(root: schema, base: uri)
        }
    }

    /// The base URI in effect at the root of `schema`.
    ///
    /// If `schema` has the dialect's id keyword, that is the base; otherwise
    /// the caller's base.
    public func base(for schema: JSONValue, in currentBase: String) -> String {
        if let id = schema[dialect.idKeyword], case .string(let s) = id {
            return resolveURI(s, against: currentBase)
        }
        return currentBase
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
        // Anchor.
        return anchors[docBase]?[fragment]
    }

    private mutating func register(root: JSONValue, base: String) {
        walk(root, currentBase: base, pointer: "")
    }

    private mutating func walk(_ schema: JSONValue, currentBase: String, pointer: String) {
        let nodeBase = base(for: schema, in: currentBase)
        let node = Node(schema: schema, base: nodeBase)
        baseToNode[nodeBase] = node
        // Register an anchor if present.
        if let anchor = schema["$anchor"], case .string(let name) = anchor {
            anchors[nodeBase, default: [:]][name] = node
        }
        // Recurse into object values and array elements.
        switch schema {
        case .object(let entries):
            for (key, value) in entries {
                let escaped = key.replacingOccurrences(of: "~", with: "~0")
                    .replacingOccurrences(of: "/", with: "~1")
                walk(value, currentBase: nodeBase, pointer: pointer + "/" + escaped)
            }
        case .array(let elements):
            for (i, element) in elements.enumerated() {
                walk(element, currentBase: nodeBase, pointer: pointer + "/" + String(i))
            }
        default:
            break
        }
    }

    private func pointer(_ doc: Node, fragment: String) -> Node? {
        var current = doc
        let tokens = String(fragment.dropFirst()).split(separator: "/")
        for raw in tokens {
            let token = raw.replacingOccurrences(of: "~1", with: "/")
                .replacingOccurrences(of: "~0", with: "~")
            switch current.schema {
            case .object(let entries):
                guard let entry = entries.first(where: { $0.0 == token }) else { return nil }
                current = Node(schema: entry.1, base: current.base)
            case .array(let elements):
                guard let i = Int(token), i < elements.count else { return nil }
                current = Node(schema: elements[i], base: current.base)
            default:
                return nil
            }
        }
        return current
    }
}

/// Resolves a relative URI reference against a base URI.
///
/// Handles the cases the test suite uses: absolute URIs, protocol-relative,
/// and relative paths resolved against the base's path.
func resolveURI(_ ref: String, against base: String) -> String {
    // Absolute URI (has a scheme).
    if ref.contains("://") {
        return ref
    }
    // Split the base into scheme+authority and path. The path starts at the
    // first "/" after the authority.
    let schemeAuthority: String
    let basePath: String
    if let colonSlash = base.range(of: "://") {
        let afterScheme = base[base.index(after: colonSlash.upperBound)...]
        if let slash = afterScheme.firstIndex(of: "/") {
            schemeAuthority = String(base[..<base.index(before: slash)])
            basePath = String(base[slash...])
        } else {
            schemeAuthority = base
            basePath = "/"
        }
    } else {
        // No scheme in base; treat the whole base as a path.
        schemeAuthority = ""
        basePath = base
    }
    let merged = mergePaths(basePath: basePath, ref: ref)
    return schemeAuthority + merged
}

/// Merges a relative `ref` against a base `path`.
private func mergePaths(basePath: String, ref: String) -> String {
    // ref starting with "/" replaces the whole path.
    if ref.hasPrefix("/") {
        return ref
    }
    // Otherwise, resolve against the base path's directory.
    let lastSlash = basePath.lastIndex(of: "/")
    let dir: String
    if let ls = lastSlash {
        dir = String(basePath[...ls])
    } else {
        dir = "/"
    }
    return dir + ref
}
