/// A JSON Schema validator.
///
/// M0 stub: only the boolean schemas are implemented; every other schema
/// fails. The real implementation lands in M1–M3.
public struct Validator: Sendable {
    public init() {}

    /// Validates `instance` against `schema`.
    public func validate(instance: JSONValue, schema: JSONValue) -> Bool {
        switch schema {
        case .bool(true):
            return true
        case .bool(false):
            return false
        default:
            return false
        }
    }
}
