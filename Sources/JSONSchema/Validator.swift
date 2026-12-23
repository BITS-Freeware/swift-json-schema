import Foundation

/// Validates a JSON value against a JSON Schema.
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
    /// Returns false when validation cannot be completed: a limit is hit
    /// (nesting deeper than `limits.maxDepth`, or an unusable `pattern`), or
    /// a reference cannot be resolved. Use `validateChecked` to tell that
    /// apart from an instance that is simply invalid.
    public func validate(_ instance: JSONValue, schema: JSONValue, base: String) -> Bool {
        (try? validateChecked(instance, schema: schema, base: base)) ?? false
    }

    /// Like `validate`, but throws `ValidationLimitError` when validation
    /// cannot be completed instead of reporting the instance as invalid.
    public func validateChecked(_ instance: JSONValue, schema: JSONValue, base: String) throws -> Bool {
        let evaluation = Evaluation(self, collecting: false)
        let valid = evaluation.run(instance, schema: schema, base: base).valid
        if let failure = evaluation.failure { throw failure }
        return valid
    }
}
