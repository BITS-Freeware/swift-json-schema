import Foundation
import XCTest
@testable import JSONSchema

/// The three outputs come from one evaluation; these tests keep them that way
/// and cover what the conformance suite leaves out.
final class EvaluationTests: XCTestCase {
    private func setUp(_ schemaText: String, _ dialect: SchemaDialect = .v2020_12, external: [String: JSONValue] = [:]) throws -> (Validator, JSONValue) {
        let schema = try JSONValue.parse(schemaText)
        let resolver = SchemaResolver(root: schema, external: external, dialect: dialect)
        return (Validator(resolver: resolver, dialect: dialect), schema)
    }

    private func errors(_ schemaText: String, _ instance: String, _ dialect: SchemaDialect = .v2020_12) throws -> [String] {
        let (validator, schema) = try setUp(schemaText, dialect)
        let value = try JSONValue.parse(instance)
        let found = validator.validateBasic(value, schema: schema, base: SchemaResolver.defaultBase)
        XCTAssertEqual(found.isEmpty, validator.validate(value, schema: schema, base: SchemaResolver.defaultBase))
        return found.map { "\($0.instancePath) \($0.keyword)" }
    }

    func testEveryOutputAgreesOnTheWholeSuite() throws {
        var count = 0
        for file in try Conformance.loadFiles() {
            for dialect in Conformance.dialects {
                for testCase in file.cases where Conformance.isCompatible(testCase.compatibility, with: dialect) {
                    let resolver = SchemaResolver(root: testCase.schema, external: testCase.externalSchemas, dialect: dialect.schemaDialect)
                    let validator = Validator(resolver: resolver, dialect: dialect.schemaDialect, validateFormats: true)
                    for test in testCase.tests {
                        let flag = validator.validate(test.data, schema: testCase.schema, base: SchemaResolver.defaultBase)
                        let detailed = validator.validateDetailed(test.data, schema: testCase.schema, base: SchemaResolver.defaultBase)
                        XCTAssertEqual(flag, detailed.valid, "\(file.name): \(testCase.description) / \(test.description)")
                        XCTAssertEqual(flag, detailed.allErrors.isEmpty, "\(file.name): \(testCase.description) / \(test.description)")
                        count += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(count, 6_000)
    }

    func testKeywordsThatTheDetailedOutputUsedToIgnore() throws {
        XCTAssertEqual(try errors(#"{"minItems": 2}"#, "[1]"), [" minItems"])
        XCTAssertEqual(try errors(#"{"maxItems": 1}"#, "[1, 2]"), [" maxItems"])
        XCTAssertEqual(try errors(#"{"uniqueItems": true}"#, "[1, 1.0]"), [" uniqueItems"])
        XCTAssertEqual(try errors(#"{"contains": {}, "maxContains": 1}"#, "[1, 2]"), [" maxContains"])
        XCTAssertEqual(try errors(#"{"dependentRequired": {"a": ["b"]}}"#, #"{"a": 1}"#), [" dependentRequired"])
        XCTAssertEqual(try errors(#"{"unevaluatedProperties": false}"#, #"{"a": 1}"#), ["/a unevaluatedProperties"])
        XCTAssertEqual(try errors(#"{"prefixItems": [true], "unevaluatedItems": false}"#, "[1, 2]"), ["/1 unevaluatedItems"])
        XCTAssertEqual(try errors(#"{"properties": {"a": false}}"#, #"{"a": 1}"#), ["/a false"])
        XCTAssertEqual(try errors("false", "1"), [" false"])
    }

    func testSubschemasThatMayFailAreNotErrors() throws {
        XCTAssertEqual(try errors(#"{"not": {"type": "string"}}"#, "5"), [])
        XCTAssertEqual(try errors(#"{"anyOf": [{"type": "string"}, {"type": "integer"}]}"#, "5"), [])
        XCTAssertEqual(try errors(#"{"oneOf": [{"type": "string"}, {"type": "integer"}]}"#, "5"), [])
        XCTAssertEqual(try errors(#"{"if": {"type": "string"}, "then": false, "else": {"minimum": 3}}"#, "5"), [])
        XCTAssertEqual(try errors(#"{"contains": {"type": "string"}}"#, #"[1, "a"]"#), [])
        // When no branch matches, the reasons are reported.
        XCTAssertEqual(try errors(#"{"anyOf": [{"type": "string"}, {"minimum": 9}]}"#, "5"), [" anyOf", " type", " minimum"])
        // A failed `not` elsewhere does not leak into the errors of its parent.
        XCTAssertEqual(try errors(#"{"not": {"type": "string"}, "minimum": 9}"#, "5"), [" minimum"])
    }

    func testReferencesApplyTogether() throws {
        let schema = ##"{"$defs": {"a": {"$dynamicAnchor": "a", "type": "integer"}, "b": {"minimum": 3}}, "$ref": "#/$defs/b", "$dynamicRef": "#a"}"##
        XCTAssertEqual(try errors(schema, "5"), [])
        XCTAssertEqual(try errors(schema, "3.5"), [" type"])
        XCTAssertEqual(try errors(schema, "1"), [" minimum"])
    }

    func testKeywordsOfLaterDraftsAreIgnored() throws {
        let schema = #"{"dependentRequired": {"a": ["b"]}, "dependentSchemas": {"a": false}, "unevaluatedProperties": false}"#
        XCTAssertEqual(try errors(schema, #"{"a": 1}"#, .draft07), [])
        XCTAssertEqual(try errors(#"{"contains": {"type": "integer"}, "minContains": 2}"#, "[1]", .draft07), [])
        XCTAssertEqual(try errors(#"{"contains": {"type": "integer"}, "minContains": 2}"#, "[1]", .v2019_09), [" contains"])
    }

    func testUnresolvedReferenceIsNotJustInvalid() throws {
        for (keyword, ref) in [("$ref", "#/$defs/missing"), ("$ref", "other.json"), ("$dynamicRef", "#missing")] {
            let (validator, schema) = try setUp(#"{"\#(keyword)": "\#(ref)"}"#)
            XCTAssertFalse(validator.validate(.null, schema: schema, base: SchemaResolver.defaultBase))
            XCTAssertThrowsError(try validator.validateChecked(.null, schema: schema, base: SchemaResolver.defaultBase)) {
                XCTAssertEqual($0 as? ValidationLimitError, .unresolvedReference(ref))
            }
        }
    }

    func testArrayIndexesInPointersAreChecked() throws {
        // A negative index used to crash.
        for ref in ["#/prefixItems/-1", "#/prefixItems/+0", "#/prefixItems/00000000000000000000009", "#/prefixItems/1"] {
            let (validator, schema) = try setUp(#"{"prefixItems": [{"type": "null"}], "$ref": "\#(ref)"}"#)
            XCTAssertThrowsError(try validator.validateChecked(.null, schema: schema, base: SchemaResolver.defaultBase), ref)
        }
        let (validator, schema) = try setUp(##"{"prefixItems": [{"type": "null"}], "$ref": "#/prefixItems/0"}"##)
        XCTAssertTrue(try validator.validateChecked(.null, schema: schema, base: SchemaResolver.defaultBase))
    }

    func testMetaschemaStyleIdentifiers() throws {
        // Draft-07 identifiers usually end in an empty fragment.
        let external = try JSONValue.parse(#"{"$id": "http://example.com/a#", "type": "integer"}"#)
        for key in ["http://example.com/a#", "http://example.com/a", "http://example.com/b"] {
            let (validator, schema) = try setUp(#"{"$ref": "http://example.com/a#"}"#, .draft07, external: [key: external])
            XCTAssertTrue(try validator.validateChecked(.number(JSONNumber(1)), schema: schema, base: SchemaResolver.defaultBase), key)
            XCTAssertFalse(try validator.validateChecked(.null, schema: schema, base: SchemaResolver.defaultBase), key)
        }
    }

    func testLargeObjectsTakeLinearTime() throws {
        // Looking each key up from the start would need minutes here.
        let count = 100_000
        let members = (0..<count).map { ("k\($0)", JSONValue.number(JSONNumber($0))) }
        let (validator, schema) = try setUp(#"""
            {"properties": {"k1": true}, "patternProperties": {"^k2": true}, "additionalProperties": {"type": "integer"},
             "required": ["k99999"], "unevaluatedProperties": false}
            """#)
        let start = Date()
        XCTAssertTrue(validator.validate(.object(members), schema: schema, base: SchemaResolver.defaultBase))
        XCTAssertLessThan(Date().timeIntervalSince(start), 30)
    }

    func testParserRefusesWhatJSONForbids() {
        for text in ["\"a\nb\"", "\"\t\"", "\"\u{0}\"", #""\u+123""#, #""\u12 3""#, #""\ud83d\u+c32""#] {
            XCTAssertThrowsError(try JSONValue.parse(text), text.debugDescription)
        }
    }
}
