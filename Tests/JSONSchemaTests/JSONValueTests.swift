import XCTest
import JSONSchema

final class JSONValueTests: XCTestCase {
    func testParsePrimitives() throws {
        XCTAssertEqual(try JSONValue.parse("null"), .null)
        XCTAssertEqual(try JSONValue.parse("true"), .bool(true))
        XCTAssertEqual(try JSONValue.parse("false"), .bool(false))
        XCTAssertEqual(try JSONValue.parse("42"), .number(JSONNumber(text: "42", double: 42)))
        XCTAssertEqual(try JSONValue.parse("-7.5"), .number(JSONNumber(text: "-7.5", double: -7.5)))
        XCTAssertEqual(try JSONValue.parse("1e3"), .number(JSONNumber(text: "1e3", double: 1000)))
        XCTAssertEqual(try JSONValue.parse("\"hi\""), .string("hi"))
    }

    func testParseKeepsNumberText() throws {
        let value = try JSONValue.parse("1.10000000000000000000000000001")
        guard case .number(let n) = value else { return XCTFail("not a number") }
        XCTAssertEqual(n.text, "1.10000000000000000000000000001")
    }

    func testParseKeepsKeyOrder() throws {
        let value = try JSONValue.parse(#"{"b": 1, "a": 2, "c": 3}"#)
        XCTAssertEqual(value.keys, ["b", "a", "c"])
        XCTAssertEqual(value["a"], .number(JSONNumber(text: "2", double: 2)))
    }

    func testParseEscapes() throws {
        XCTAssertEqual(try JSONValue.parse(#""a\"b\\c\n""#), .string("a\"b\\c\n"))
        XCTAssertEqual(try JSONValue.parse(#""é""#), .string("é"))
        XCTAssertEqual(try JSONValue.parse(#""😀""#), .string("😀"))
        XCTAssertEqual(try JSONValue.parse(#""\uD83D\uDE00""#), .string("😀"))
    }

    func testParseCombiningMarkAfterQuote() throws {
        // U+302E COIN-TA MARK is a combining character: as a grapheme cluster it
        // merges with the preceding quote, so the parser must iterate scalars.
        let text = "\"〮실례.테스트\""
        XCTAssertEqual(try JSONValue.parse(text), .string("〮실례.테스트"))
        // A combining mark must not hide a structural character either.
        let obj = "{\"k〮\": 1}"
        let value = try JSONValue.parse(obj)
        XCTAssertEqual(value.keys, ["k〮"])
    }

    func testParseNested() throws {
        let value = try JSONValue.parse(#"{"a": [1, {"b": null}], "c": []}"#)
        XCTAssertEqual(value.keys, ["a", "c"])
        let a = value["a"]!
        XCTAssertEqual(a.elements?.count, 2)
        let c = value["c"]!
        XCTAssertEqual(c.elements, [])
    }

    func testParseErrors() {
        XCTAssertThrowsError(try JSONValue.parse(""))
        XCTAssertThrowsError(try JSONValue.parse("{"))
        XCTAssertThrowsError(try JSONValue.parse("[1,]"))
        XCTAssertThrowsError(try JSONValue.parse("tru"))
        XCTAssertThrowsError(try JSONValue.parse("01"))
        XCTAssertThrowsError(try JSONValue.parse("1.2.3"))
        XCTAssertThrowsError(try JSONValue.parse("1e"))
        XCTAssertThrowsError(try JSONValue.parse(#""unterminated"#))
        XCTAssertThrowsError(try JSONValue.parse("{} extra"))
    }

    func testRoundTrip() throws {
        let original = #"{"s":"a\"b\n😀","n":-1.5e3,"arr":[true,false,null,[]],"obj":{}}"#
        let value = try JSONValue.parse(original)
        let serialized = value.toJSONString()
        let reparsed = try JSONValue.parse(serialized)
        XCTAssertEqual(value, reparsed)
        // Number text is preserved through the round trip.
        XCTAssertEqual(value["n"], .number(JSONNumber(text: "-1.5e3", double: -1500)))
    }

    func testSerializePretty() throws {
        let value = try JSONValue.parse(#"{"a": [1]}"#)
        let pretty = value.toJSONString(pretty: true)
        XCTAssertEqual(pretty, "{\n  \"a\": [\n    1\n  ]\n}")
    }

    func testSerializeEmpty() {
        XCTAssertEqual(JSONValue.array([]).toJSONString(), "[]")
        XCTAssertEqual(JSONValue.object([]).toJSONString(), "{}")
    }

    func testNumberHelpers() {
        XCTAssertTrue(JSONNumber(text: "5", double: 5).isInteger)
        XCTAssertFalse(JSONNumber(text: "5.5", double: 5.5).isInteger)
        XCTAssertEqual(JSONNumber(5).text, "5")
        XCTAssertEqual(JSONNumber(5.5).text, "5.5")
    }

    func testDuplicateKeysLastOneWinsAndEqualityIsReflexive() throws {
        let duplicated = try JSONValue.parse(#"{"a":1,"a":2}"#)
        XCTAssertEqual(duplicated["a"], .number(JSONNumber(2)))
        XCTAssertEqual(duplicated, duplicated)
        XCTAssertEqual(duplicated, try JSONValue.parse(#"{"a":2}"#))
        XCTAssertNotEqual(duplicated, try JSONValue.parse(#"{"a":1}"#))
        XCTAssertEqual(duplicated.hashValue, try JSONValue.parse(#"{"a":2}"#).hashValue)
        XCTAssertEqual(Set([duplicated, duplicated]).count, 1)
    }
}
