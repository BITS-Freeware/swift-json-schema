import XCTest
import JSONSchema

final class DebugRefTests: XCTestCase {
    func testBaseURIChange() throws {
        let schema: JSONValue = .object([
            ("$id", .string("http://localhost:1234/")),
            ("items", .object([
                ("$id", .string("baseUriChange/")),
                ("items", .object([
                    ("$ref", .string("folderInteger.json"))
                ]))
            ]))
        ])
        let external: [String: JSONValue] = [
            "http://localhost:1234/baseUriChange/folderInteger.json": .object([("type", .string("integer"))])
        ]
        let resolver = SchemaResolver(root: schema, external: external, dialect: .v2020_12)
        let validator = Validator(resolver: resolver, dialect: .v2020_12)
        let data1: JSONValue = .array([.array([.number(JSONNumber(1))])])
        print("DEBUG [[1]] valid:", validator.validate(data1, schema: schema, base: SchemaResolver.defaultBase))
        let data2: JSONValue = .array([.array([.string("a")])])
        print("DEBUG [[\"a\"]] valid:", validator.validate(data2, schema: schema, base: SchemaResolver.defaultBase))
    }

    func testURN() throws {
        let schema: JSONValue = .object([
            ("$id", .string("urn:uuid:deadbeef-1234-ffff-ffff-4321feebdaed")),
            ("minimum", .number(JSONNumber(30))),
            ("properties", .object([
                ("foo", .object([("$ref", .string("urn:uuid:deadbeef-1234-ffff-ffff-4321feebdaed"))]))
            ]))
        ])
        let resolver = SchemaResolver(root: schema, external: [:], dialect: .v2020_12)
        let validator = Validator(resolver: resolver, dialect: .v2020_12)
        let data: JSONValue = .object([("foo", .number(JSONNumber(37)))])
        print("DEBUG URN {foo:37} valid:", validator.validate(data, schema: schema, base: SchemaResolver.defaultBase))
    }
}
