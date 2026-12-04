import XCTest
@testable import JSONSchema

/// Regression tests for untrusted schemas and instances: nothing here may
/// crash, hang, or silently change data.
final class HostileInputTests: XCTestCase {
    private func validator(_ schemaText: String, limits: ValidationLimits = ValidationLimits()) throws -> (Validator, JSONValue) {
        let schema = try JSONValue.parse(schemaText)
        let resolver = SchemaResolver(root: schema, dialect: .v2020_12)
        return (Validator(resolver: resolver, dialect: .v2020_12, limits: limits), schema)
    }

    private func valid(_ schemaText: String, _ instanceText: String, limits: ValidationLimits = ValidationLimits()) throws -> Bool {
        let (v, schema) = try validator(schemaText, limits: limits)
        return v.validate(try JSONValue.parse(instanceText), schema: schema, base: SchemaResolver.defaultBase)
    }

    // MARK: Out-of-range numeric keywords

    func testHugeNumericKeywordsDoNotTrap() throws {
        for keyword in ["maxLength", "minLength"] {
            for huge in ["1e999", "1e30", "-1e999", "-1e30"] {
                _ = try valid("{\"\(keyword)\": \(huge)}", "\"a\"")
            }
        }
        for keyword in ["maxItems", "minItems"] {
            _ = try valid("{\"\(keyword)\": 1e999}", "[1]")
            _ = try valid("{\"\(keyword)\": 1e30}", "[1]")
        }
        for keyword in ["maxProperties", "minProperties"] {
            _ = try valid("{\"\(keyword)\": 1e999}", "{\"a\":1}")
            _ = try valid("{\"\(keyword)\": -1e30}", "{\"a\":1}")
        }
        XCTAssertTrue(try valid("{\"maxLength\": 1e999}", "\"a\""))
        XCTAssertFalse(try valid("{\"minLength\": 1e30}", "\"a\""))
    }

    func testHugeNumericKeywordsDoNotTrapInDetailedOutput() throws {
        let (v, schema) = try validator(#"{"maxLength":1e999,"minProperties":1e30,"minContains":1e30,"contains":true}"#)
        _ = v.validateBasic(try JSONValue.parse("\"a\""), schema: schema, base: SchemaResolver.defaultBase)
        _ = v.validateBasic(try JSONValue.parse("[1]"), schema: schema, base: SchemaResolver.defaultBase)
        _ = v.validateBasic(try JSONValue.parse("{\"a\":1}"), schema: schema, base: SchemaResolver.defaultBase)
    }

    func testClampedInt() {
        XCTAssertEqual(JSONNumber(1e999 as Double).clampedInt, Int.max)
        XCTAssertEqual(JSONNumber(-1e30 as Double).clampedInt, Int.min)
        XCTAssertEqual(JSONNumber(Double.nan).clampedInt, 0)
        XCTAssertEqual(JSONNumber(7.9 as Double).clampedInt, 7)
    }

    // MARK: Parser depth

    func testParserRejectsDeepNestingWithAnError() {
        let deep = String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000)
        XCTAssertThrowsError(try JSONValue.parse(deep)) { error in
            XCTAssertTrue(error is JSONParseError)
        }
        let deepObjects = String(repeating: "{\"a\":", count: 2_000) + "1" + String(repeating: "}", count: 2_000)
        XCTAssertThrowsError(try JSONValue.parse(deepObjects))
    }

    func testParserDepthLimitIsConfigurable() throws {
        let text = String(repeating: "[", count: 10) + String(repeating: "]", count: 10)
        XCTAssertNoThrow(try JSONParser(maxDepth: 10).parse(text))
        XCTAssertThrowsError(try JSONParser(maxDepth: 9).parse(text))
        let atDefault = String(repeating: "[", count: 512) + String(repeating: "]", count: 512)
        XCTAssertNoThrow(try JSONValue.parse(atDefault))
        XCTAssertThrowsError(try JSONValue.parse("[" + atDefault + "]"))
    }

    // MARK: Regular expressions

    /// Patterns that backtrack catastrophically, with a string that makes them.
    private static let slowPatterns: [(pattern: String, input: String)] = [
        ("^(a+)+$", String(repeating: "a", count: 40) + "!"),
        ("^(a|aa)+$", String(repeating: "a", count: 60) + "!"),
        ("^(a|a)*$", String(repeating: "a", count: 60) + "!"),
        ("^(a+){20}$", String(repeating: "a", count: 200) + "!"),
    ]

    func testCatastrophicPatternsTimeOutInsteadOfHanging() throws {
        let limits = ValidationLimits(maxRegexSeconds: 0.05)
        let start = Date()
        for (pattern, input) in Self.slowPatterns {
            let schemaText = "{\"pattern\":\"" + pattern.replacingOccurrences(of: "\\", with: "\\\\") + "\"}"
            let (v, schema) = try validator(schemaText, limits: limits)
            let instance = JSONValue.string(input)
            XCTAssertFalse(v.validate(instance, schema: schema, base: SchemaResolver.defaultBase), pattern)
            XCTAssertThrowsError(try v.validateChecked(instance, schema: schema, base: SchemaResolver.defaultBase), pattern) { error in
                XCTAssertEqual(error as? ValidationLimitError, .regexTimedOut(seconds: 0.05))
            }
            let detailed = v.validateDetailed(instance, schema: schema, base: SchemaResolver.defaultBase)
            XCTAssertFalse(detailed.valid, pattern)
            XCTAssertTrue(detailed.allErrors.contains { $0.keyword == "pattern" }, pattern)
        }
        // patternProperties goes through the same guard.
        let (pv, ps) = try validator(#"{"patternProperties":{"^(a+)+$":true}}"#, limits: limits)
        let object = JSONValue.object([(String(repeating: "a", count: 40) + "!", .null)])
        XCTAssertThrowsError(try pv.validateChecked(object, schema: ps, base: SchemaResolver.defaultBase))
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }

    func testOneTimeoutStopsFurtherRegexWorkInTheSameCall() throws {
        let limits = ValidationLimits(maxRegexSeconds: 0.05)
        let (v, schema) = try validator(##"{"items":{"pattern":"^(a+)+$"}}"##, limits: limits)
        let bad = JSONValue.string(String(repeating: "a", count: 40) + "!")
        let start = Date()
        XCTAssertFalse(v.validate(.array(Array(repeating: bad, count: 200)), schema: schema, base: SchemaResolver.defaultBase))
        XCTAssertFalse(v.validateBasic(.array(Array(repeating: bad, count: 200)), schema: schema, base: SchemaResolver.defaultBase).isEmpty)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testSafePatternsWithRepeatedGroupsStillWork() throws {
        XCTAssertTrue(try valid(#"{"pattern":"^([a-z]+\\.)+[a-z]+$"}"#, "\"www.example.com\""))
        XCTAssertFalse(try valid(#"{"pattern":"^([a-z]+\\.)+[a-z]+$"}"#, "\"www..com\""))
        XCTAssertTrue(try valid(#"{"pattern":"^(foo|bar)+$"}"#, "\"foobarfoo\""))
        XCTAssertTrue(try valid(#"{"pattern":"^(\\d{1,3}\\.){3}\\d{1,3}$"}"#, "\"10.0.0.255\""))
    }

    func testCanonicallyEquivalentPatternsAreCachedSeparately() throws {
        let precomposed = RegexCache.shared.regex(for: "^\u{E9}$", maxLength: 100)
        let decomposed = RegexCache.shared.regex(for: "^e\u{301}$", maxLength: 100)
        XCTAssertNotNil(precomposed)
        XCTAssertFalse(precomposed === decomposed)
    }

    func testRegexCacheIsSafeUnderConcurrentUse() {
        DispatchQueue.concurrentPerform(iterations: 64) { n in
            for k in 0..<50 {
                let pattern = "^concurrent-\((n * 7 + k) % 600)-[a-z]+$"
                XCTAssertNotNil(RegexCache.shared.regex(for: pattern, maxLength: 100))
            }
        }
    }

    func testInvalidPatternsAreTreatedTheSameWay() throws {
        for schema in [#"{"pattern":"("}"#, #"{"patternProperties":{"(":true}}"#] {
            let (v, s) = try validator(schema)
            let instance = try JSONValue.parse(schema.contains("patternProperties") ? #"{"a":1}"# : "\"a\"")
            XCTAssertFalse(v.validate(instance, schema: s, base: SchemaResolver.defaultBase))
            XCTAssertThrowsError(try v.validateChecked(instance, schema: s, base: SchemaResolver.defaultBase)) { error in
                XCTAssertEqual(error as? ValidationLimitError, .unusablePattern("("))
            }
            XCTAssertFalse(v.validateDetailed(instance, schema: s, base: SchemaResolver.defaultBase).valid)
            XCTAssertFalse(v.validateBasic(instance, schema: s, base: SchemaResolver.defaultBase).isEmpty)
        }
        // An unusable patternProperties pattern fails even when no key could match.
        let (v, s) = try validator(#"{"patternProperties":{"(":true}}"#)
        XCTAssertFalse(v.validate(.object([]), schema: s, base: SchemaResolver.defaultBase))
        XCTAssertFalse(v.validateDetailed(.object([]), schema: s, base: SchemaResolver.defaultBase).valid)
    }

    func testOverlongPatternAndInputAreLimited() throws {
        let tiny = ValidationLimits(maxPatternLength: 5, maxRegexInputLength: 4)
        XCTAssertFalse(try valid(#"{"pattern":"^abcdefgh$"}"#, "\"abcdefgh\"", limits: tiny))
        let (v, schema) = try validator(#"{"pattern":"^a+$"}"#, limits: tiny)
        XCTAssertThrowsError(try v.validateChecked(try JSONValue.parse("\"aaaaaaa\""), schema: schema, base: SchemaResolver.defaultBase)) { error in
            XCTAssertEqual(error as? ValidationLimitError, .regexInputTooLong(limit: 4))
        }
        XCTAssertTrue(try v.validateChecked(try JSONValue.parse("\"aaa\""), schema: schema, base: SchemaResolver.defaultBase))
    }

    func testRegexIsCompiledOnce() throws {
        let pattern = "^cache-test-[0-9]+$"
        XCTAssertNotNil(RegexCache.shared.regex(for: pattern, maxLength: 1000))
        let a = RegexCache.shared.regex(for: pattern, maxLength: 1000)
        let b = RegexCache.shared.regex(for: pattern, maxLength: 1000)
        XCTAssertTrue(a === b)
    }

    // MARK: Code point lengths

    func testLengthsCountCodePoints() throws {
        let decomposed = "\"e\\u0301\""   // 2 code points, 1 grapheme
        XCTAssertTrue(try valid(#"{"minLength":2}"#, decomposed))
        XCTAssertFalse(try valid(#"{"maxLength":1}"#, decomposed))
        let family = "\"\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\""   // 5 code points
        XCTAssertFalse(try valid(#"{"maxLength":1}"#, family))
        XCTAssertTrue(try valid(#"{"maxLength":5,"minLength":5}"#, family))
    }

    // MARK: uniqueItems

    func testUniqueItemsIsNotQuadratic() throws {
        let elements = (0..<20_000).map { JSONValue.number(JSONNumber($0)) }
        let (v, schema) = try validator(#"{"uniqueItems":true}"#)
        let start = Date()
        XCTAssertTrue(v.validate(.array(elements), schema: schema, base: SchemaResolver.defaultBase))
        XCTAssertFalse(v.validate(.array(elements + [elements[0]]), schema: schema, base: SchemaResolver.defaultBase))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    // MARK: Depth

    func testDeepInstanceThroughRefIsAnErrorNotInvalid() throws {
        let (v, schema) = try validator(##"{"items":{"$ref":"#"}}"##)
        // 150 nested arrays need about 300 levels of evaluation (items, then
        // $ref, per array): past the default 256, but shallow enough that a
        // debug build's validator frames fit the 8 MB main-thread stack.
        let instance = try JSONValue.parse(String(repeating: "[", count: 150) + String(repeating: "]", count: 150))
        XCTAssertFalse(v.validate(instance, schema: schema, base: SchemaResolver.defaultBase))
        XCTAssertThrowsError(try v.validateChecked(instance, schema: schema, base: SchemaResolver.defaultBase)) { error in
            XCTAssertEqual(error as? ValidationLimitError, .depthExceeded(limit: 256))
        }
        let roomy = try validator(##"{"items":{"$ref":"#"}}"##, limits: ValidationLimits(maxDepth: 400))
        XCTAssertTrue(try roomy.0.validateChecked(instance, schema: roomy.1, base: SchemaResolver.defaultBase))
    }

    func testReferenceCycleTerminates() throws {
        let (v, schema) = try validator(##"{"$ref":"#"}"##)
        let instance = JSONValue.null
        XCTAssertFalse(v.validate(instance, schema: schema, base: SchemaResolver.defaultBase))
        XCTAssertThrowsError(try v.validateChecked(instance, schema: schema, base: SchemaResolver.defaultBase))
        let detailed = v.validateDetailed(instance, schema: schema, base: SchemaResolver.defaultBase)
        XCTAssertFalse(detailed.valid)
        XCTAssertTrue(detailed.allErrors.contains { $0.keyword == "depth" })
    }

    func testNotDoesNotTurnALimitFailureIntoValid() throws {
        let (v, schema) = try validator(##"{"not":{"$ref":"#/$defs/loop"},"$defs":{"loop":{"$ref":"#/$defs/loop"}}}"##)
        XCTAssertFalse(v.validate(.null, schema: schema, base: SchemaResolver.defaultBase))
    }

    // MARK: Numbers

    func testLargeIntegersAreNotConflated() throws {
        XCTAssertFalse(try valid(#"{"const":9007199254740993}"#, "9007199254740992"))
        XCTAssertTrue(try valid(#"{"const":9007199254740993}"#, "9007199254740993"))
        XCTAssertTrue(try valid(#"{"const":1}"#, "1.0"))
        XCTAssertTrue(try valid(#"{"uniqueItems":true}"#, "[9007199254740992, 9007199254740993]"))
        XCTAssertFalse(try valid(#"{"uniqueItems":true}"#, "[1, 1.0]"))
        XCTAssertFalse(try valid(#"{"maximum":9007199254740992}"#, "9007199254740993"))
        XCTAssertEqual(JSONNumber(text: "1e2", double: 100), JSONNumber(100))
        XCTAssertEqual(Set([JSONValue.number(JSONNumber(text: "1.0", double: 1)), .number(JSONNumber(1))]).count, 1)
    }

    func testMultipleOfIsExact() throws {
        XCTAssertFalse(try valid(#"{"multipleOf":1}"#, "1.0000000001"))
        XCTAssertTrue(try valid(#"{"multipleOf":0.0001}"#, "0.0075"))
        XCTAssertFalse(try valid(#"{"multipleOf":0.0001}"#, "0.00751"))
        XCTAssertTrue(try valid(#"{"multipleOf":1.5}"#, "4.5"))
        XCTAssertFalse(try valid(#"{"multipleOf":0.123456789}"#, "1e308"))
        XCTAssertTrue(try valid(#"{"multipleOf":3}"#, "9007199254740993"))
        XCTAssertFalse(try valid(#"{"multipleOf":2}"#, "9007199254740993"))
    }

    // MARK: Strings and keys

    func testObjectKeysCompareByCodePoints() throws {
        let precomposed = try JSONValue.parse("{\"\u{E9}\":1}")
        let decomposed = try JSONValue.parse("{\"e\u{301}\":1}")
        XCTAssertNotEqual(precomposed, decomposed)
        XCTAssertNil(precomposed["e\u{301}"])
        XCTAssertNotNil(precomposed["\u{E9}"])
        XCTAssertFalse(try valid("{\"const\":{\"\u{E9}\":1}}", "{\"e\u{301}\":1}"))
        // Properties named with canonically equivalent keys are distinct.
        XCTAssertFalse(try valid("{\"properties\":{\"\u{E9}\":true},\"additionalProperties\":false}", "{\"e\u{301}\":1}"))
    }

    func testLoneSurrogatesAreErrors() throws {
        XCTAssertThrowsError(try JSONValue.parse(#""\ud800""#))
        XCTAssertThrowsError(try JSONValue.parse(#""\ud800x""#))
        XCTAssertThrowsError(try JSONValue.parse(#""\udc00""#))
        XCTAssertThrowsError(try JSONValue.parse(#""\ud800A""#))
        XCTAssertEqual(try JSONValue.parse(#""😀""#), .string("\u{1F600}"))
    }
}
