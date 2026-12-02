import XCTest
import JSONSchema

final class OutputFormatTests: XCTestCase {
    private func validator(_ schemaJSON: String, formats: Bool = false) throws -> Validator {
        let schema = try JSONValue.parse(schemaJSON)
        let resolver = SchemaResolver(root: schema, external: [:], dialect: .v2020_12)
        return Validator(resolver: resolver, dialect: .v2020_12, validateFormats: formats)
    }

    private let schema = #"""
        {
          "type": "object",
          "required": ["name"],
          "properties": {
            "name": { "type": "string", "minLength": 2 },
            "age": { "type": "integer", "minimum": 0, "maximum": 120 }
          }
        }
        """#

    func testFlagValid() throws {
        let v = try validator(schema)
        let ok = try JSONValue.parse(#"{"name": "alice", "age": 30}"#)
        XCTAssertTrue(v.validate(ok, schema: try JSONValue.parse(schema), base: "http://localhost:1234/"))
    }

    func testFlagInvalid() throws {
        let v = try validator(schema)
        let bad = try JSONValue.parse(#"{"name": "a", "age": 200}"#)
        XCTAssertFalse(v.validate(bad, schema: try JSONValue.parse(schema), base: "http://localhost:1234/"))
    }

    func testBasicEmptyWhenValid() throws {
        let v = try validator(schema)
        let ok = try JSONValue.parse(#"{"name": "alice", "age": 30}"#)
        let errors = v.validateBasic(ok, schema: try JSONValue.parse(schema), base: "http://localhost:1234/")
        XCTAssertTrue(errors.isEmpty)
    }

    func testBasicReportsEveryError() throws {
        let v = try validator(schema)
        let bad = try JSONValue.parse(#"{"name": "a", "age": 200}"#)
        let errors = v.validateBasic(bad, schema: try JSONValue.parse(schema), base: "http://localhost:1234/")
        // name too short + age too large.
        XCTAssertEqual(errors.count, 2)
        let keywords = Set(errors.map { $0.keyword })
        XCTAssertTrue(keywords.contains("minLength"))
        XCTAssertTrue(keywords.contains("maximum"))
        // Paths point at the offending values.
        XCTAssertTrue(errors.contains { $0.instancePath == "/name" && $0.keyword == "minLength" })
        XCTAssertTrue(errors.contains { $0.instancePath == "/age" && $0.keyword == "maximum" })
    }

    func testBasicReportsMissingRequired() throws {
        let v = try validator(schema)
        let bad = try JSONValue.parse(#"{"age": 5}"#)
        let errors = v.validateBasic(bad, schema: try JSONValue.parse(schema), base: "http://localhost:1234/")
        XCTAssertTrue(errors.contains { $0.keyword == "required" && $0.instancePath == "" })
    }

    func testDetailedValid() throws {
        let v = try validator(schema)
        let ok = try JSONValue.parse(#"{"name": "alice", "age": 30}"#)
        let result = v.validateDetailed(ok, schema: try JSONValue.parse(schema), base: "http://localhost:1234/")
        XCTAssertTrue(result.valid)
        XCTAssertTrue(result.allErrors.isEmpty)
    }

    func testDetailedInvalidTree() throws {
        let v = try validator(schema)
        let bad = try JSONValue.parse(#"{"name": "a", "age": 200}"#)
        let result = v.validateDetailed(bad, schema: try JSONValue.parse(schema), base: "http://localhost:1234/")
        XCTAssertFalse(result.valid)
        // The root node is invalid; the property children carry the errors.
        let nameChild = result.children.first { $0.keyword == "properties" && $0.label == "name" }
        XCTAssertNotNil(nameChild)
        XCTAssertEqual(nameChild?.instancePath, "/name")
        XCTAssertTrue(nameChild?.result.errors.contains { $0.keyword == "minLength" } ?? false)
        let ageChild = result.children.first { $0.keyword == "properties" && $0.label == "age" }
        XCTAssertTrue(ageChild?.result.errors.contains { $0.keyword == "maximum" } ?? false)
        // allErrors flattens the whole tree.
        XCTAssertEqual(result.allErrors.count, 2)
    }

    func testDetailedArrayItems() throws {
        let v = try validator(#"{"type": "array", "items": {"type": "integer", "minimum": 0}}"#)
        let bad = try JSONValue.parse(#"[-1, 5, 3]"#)
        let result = v.validateDetailed(bad, schema: try JSONValue.parse(#"{"type": "array", "items": {"type": "integer", "minimum": 0}}"#), base: "http://localhost:1234/")
        XCTAssertFalse(result.valid)
        let itemChild = result.children.first { $0.keyword == "items" && $0.instancePath == "/0" }
        XCTAssertNotNil(itemChild)
        XCTAssertTrue(itemChild?.result.errors.contains { $0.keyword == "minimum" } ?? false)
    }

    func testFormatAssertionInBasic() throws {
        let v = try validator(#"{"type": "string", "format": "email"}"#, formats: true)
        let bad = try JSONValue.parse(#""not-an-email""#)
        let errors = v.validateBasic(bad, schema: try JSONValue.parse(#"{"type": "string", "format": "email"}"#), base: "http://localhost:1234/")
        XCTAssertTrue(errors.contains { $0.keyword == "format" })
    }

    func testFormatAnnotationByDefault() throws {
        let v = try validator(#"{"type": "string", "format": "email"}"#, formats: false)
        let bad = try JSONValue.parse(#""not-an-email""#)
        let errors = v.validateBasic(bad, schema: try JSONValue.parse(#"{"type": "string", "format": "email"}"#), base: "http://localhost:1234/")
        XCTAssertTrue(errors.isEmpty)
    }
}
