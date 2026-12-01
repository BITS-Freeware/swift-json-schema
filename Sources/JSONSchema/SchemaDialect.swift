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
    var idKeyword: String {
        switch self {
        case .draft07: return "id"
        case .v2019_09, .v2020_12: return "$id"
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
}
