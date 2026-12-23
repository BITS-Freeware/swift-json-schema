/// The JSON Schema dialect a validation run targets.
///
/// Drafts differ in a few keyword behaviors: which keyword changes the base
/// URI (`id` vs `$id`), whether `$ref` is exclusive, and the array-item
/// keywords (`items`/`additionalItems` vs `prefixItems`/`items`).
public enum SchemaDialect: Sendable {
    case draft07
    case v2019_09
    case v2020_12

    /// The dialect that `schema` declares with `$schema`, or nil when it
    /// declares none or one that this library does not know.
    init?(of schema: JSONValue) {
        guard case .object = schema, case .string(let uri)? = schema["$schema"] else { return nil }
        switch uri.hasSuffix("#") ? String(uri.dropLast()) : uri {
        case "http://json-schema.org/draft-07/schema": self = .draft07
        case "https://json-schema.org/draft/2019-09/schema": self = .v2019_09
        case "https://json-schema.org/draft/2020-12/schema": self = .v2020_12
        default: return nil
        }
    }

    /// The keywords that change the base URI in this dialect. Draft-07 uses
    /// `$id`; `id`, the keyword of draft-04, is accepted there too.
    var idKeywords: [String] {
        switch self {
        case .draft07: return ["$id", "id"]
        case .v2019_09, .v2020_12: return ["$id"]
        }
    }

    /// Whether `$ref` is exclusive (sibling keywords ignored) in this dialect.
    /// In 2019-09 and 2020-12, `$ref` applies alongside sibling keywords.
    var refIsExclusive: Bool {
        switch self {
        case .draft07: return true
        case .v2019_09, .v2020_12: return false
        }
    }

    /// The URI of the validation vocabulary in this dialect, or nil for
    /// draft-07 (which predates vocabularies and always validates).
    var validationVocabularyURI: String? {
        switch self {
        case .draft07: return nil
        case .v2019_09: return "https://json-schema.org/draft/2019-09/vocab/validation"
        case .v2020_12: return "https://json-schema.org/draft/2020-12/vocab/validation"
        }
    }

    /// The URI of the format-assertion vocabulary in this dialect, or nil for
    /// dialects that predate vocabularies (draft-07, 2019-09). When a schema's
    /// metaschema lists this vocabulary as enabled, `format` is an assertion.
    var formatAssertionVocabularyURI: String? {
        switch self {
        case .draft07, .v2019_09: return nil
        case .v2020_12: return "https://json-schema.org/draft/2020-12/vocab/format-assertion"
        }
    }
}
