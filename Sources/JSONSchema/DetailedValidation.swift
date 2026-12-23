import Foundation

// MARK: - Output types

/// A single validation error, as reported by the basic and detailed output
/// formats.
public struct ValidationError: Sendable, Equatable {
    /// JSON pointer to the instance value that failed (empty string for the
    /// root).
    public let instancePath: String
    /// The schema keyword that failed (e.g. `"type"`, `"required"`).
    public let keyword: String
    /// A human-readable explanation.
    public let message: String

    public init(instancePath: String, keyword: String, message: String) {
        self.instancePath = instancePath
        self.keyword = keyword
        self.message = message
    }

    public var description: String {
        let loc = instancePath.isEmpty ? "(root)" : instancePath
        return "\(loc): \(keyword) — \(message)"
    }
}

/// A node in the detailed validation tree.
public struct ValidationResult: Sendable {
    /// Whether the instance is valid against this schema node.
    public let valid: Bool
    /// Errors found directly at this node (keyword failures, not from
    /// subschemas).
    public let errors: [ValidationError]
    /// Results for each subschema that was applied at this node.
    public let children: [ValidationChild]

    public init(valid: Bool, errors: [ValidationError], children: [ValidationChild]) {
        self.valid = valid
        self.errors = errors
        self.children = children
    }

    /// The errors that make this node invalid, including those of nested
    /// children, in document order. Empty when the node is valid: a branch of
    /// `anyOf` that does not match, or a `not` that rightly fails, is not an
    /// error.
    public var allErrors: [ValidationError] {
        if valid { return [] }
        return errors + children.filter(\.isRequired).flatMap { $0.result.allErrors }
    }
}

/// A child node in a detailed validation tree: the result of applying one
/// subschema to one instance value.
public struct ValidationChild: Sendable {
    /// The keyword that produced this child (e.g. `"properties"`, `"items"`).
    public let keyword: String
    /// A label identifying which subschema/property/index this is.
    public let label: String
    /// The JSON pointer of the instance value this child validated.
    public let instancePath: String
    /// The child's result.
    public let result: ValidationResult
    /// Whether a failure of this child counts against its parent. False for
    /// a subschema that may fail while the parent is valid: the schema of
    /// `not` or `if`, a branch of `anyOf` or `oneOf` when another matched,
    /// and an item that `contains` did not need.
    public let isRequired: Bool

    public init(keyword: String, label: String, instancePath: String, result: ValidationResult, isRequired: Bool = true) {
        self.keyword = keyword
        self.label = label
        self.instancePath = instancePath
        self.result = result
        self.isRequired = isRequired
    }
}

// MARK: - Entry points

/// Produces basic and detailed validation output: every error, not only the
/// first one. It runs the same evaluation as `Validator.validate`, so the
/// two always agree on validity.
public struct DetailedValidator: Sendable {
    private let validator: Validator

    public init(resolver: SchemaResolver, dialect: SchemaDialect, validateFormats: Bool = false, limits: ValidationLimits = ValidationLimits()) {
        validator = Validator(resolver: resolver, dialect: dialect, validateFormats: validateFormats, limits: limits)
    }

    /// Detailed output: a tree mirroring the schema applicators.
    public func validateDetailed(_ instance: JSONValue, schema: JSONValue, base: String) -> ValidationResult {
        validator.validateDetailed(instance, schema: schema, base: base)
    }

    /// Basic output: a flat list of every error in the instance.
    public func validateBasic(_ instance: JSONValue, schema: JSONValue, base: String) -> [ValidationError] {
        validator.validateBasic(instance, schema: schema, base: base)
    }
}

public extension Validator {
    /// Basic output: a flat list of every error in the instance.
    func validateBasic(_ instance: JSONValue, schema: JSONValue, base: String) -> [ValidationError] {
        validateDetailed(instance, schema: schema, base: base).allErrors
    }

    /// Detailed output: a tree mirroring the schema applicators.
    ///
    /// A limit that stops validation, or a reference that cannot be
    /// resolved, is reported as an error of the root.
    func validateDetailed(_ instance: JSONValue, schema: JSONValue, base: String) -> ValidationResult {
        let evaluation = Evaluation(self, collecting: true)
        let result = evaluation.run(instance, schema: schema, base: base).result
        guard let failure = evaluation.failure else { return result }
        let error = ValidationError(instancePath: "", keyword: failure.keyword, message: failure.description)
        return ValidationResult(valid: false, errors: result.errors + [error], children: result.children)
    }
}
