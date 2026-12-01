/// The JSON Schema dialect a validation run targets.
///
/// Drafts differ in a few keyword behaviors: which keyword changes the base
/// URI (`id` vs `$id`), whether `$ref` is exclusive, and the array-item
/// keywords (`items`/`additionalItems` vs `prefixItems`/`items`).
public enum SchemaDialect: Sendable {
    case draft07
    case v2019_09
    case v2020_12

    /// The keyword that changes the base URI in this dialect.
    /// Draft-07 uses `id`; 2019-09 and 2020-12 use `$id`. The test suite
    /// also uses `$id` in draft-07 tests (compatibility "6"), so we accept
    /// both keywords in all dialects.
    var idKeyword: String {
        switch self {
        case .draft07: return "id"
        case .v2019_09, .v2020_12: return "$id"
        }
    }

    /// All keywords that change the base URI in this dialect.
    var idKeywords: [String] {
        switch self {
        case .draft07: return ["id", "$id"]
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
