import XCTest
@testable import JSONSchema

/// A seeded mutation fuzzer over the vendored conformance corpus. Nothing it
/// generates may crash or hang; a crash kills the test process, so a failing
/// seed is the last one printed with `FUZZ_VERBOSE=1`.
final class FuzzTests: XCTestCase {
    static let pool: [String] = [
        "\u{FEFF}", "\\ud800", "\\udc00", "\\ud83d\\ude00", "\u{0660}", "\u{FF11}", "e\u{301}", "\u{200D}",
        "1e999999999", "-1e-999999999", String(repeating: "9", count: 400), "0.", "-", "1e", "\\u12", "\\",
        "\"", "[", "]", "{", "}", ":", ",", "null", "tru", "0e0", "-0", "1E400", ".5", "\u{0}", "\u{10FFFF}",
    ]

    static func mutate(_ text: String, _ g: inout SeededGenerator) -> String {
        var s = Array(text.unicodeScalars)
        for _ in 0..<(1 + g.below(3)) {
            guard !s.isEmpty else { break }
            let at = g.below(s.count)
            switch g.below(8) {
            case 0: s.removeSubrange(at..<min(s.count, at + 1 + g.below(5)))          // delete
            case 1: s.removeSubrange(at...)                                           // truncate
            case 2: s.insert(contentsOf: s[at..<min(s.count, at + 1 + g.below(20))], at: at) // duplicate
            case 3: s.insert(contentsOf: Self.pool[g.below(Self.pool.count)].unicodeScalars, at: at)
            case 4: s[at] = Unicode.Scalar(UInt8(g.below(128)))                       // byte flip
            case 5: s.insert(contentsOf: String(repeating: "[", count: 1 + g.below(700)).unicodeScalars, at: at)
            case 6: s.insert(contentsOf: String(repeating: "{\"a\":", count: 1 + g.below(700)).unicodeScalars, at: at)
            default: s[at] = Unicode.Scalar(UInt32(0x80 + g.below(0xD000))) ?? "x"   // odd Unicode
            }
        }
        return String(String.UnicodeScalarView(s))
    }

    func testMutatedCorpusNeverCrashes() throws {
        let cases = Int(ProcessInfo.processInfo.environment["FUZZ_CASES"] ?? "") ?? 300
        let firstSeed = UInt64(ProcessInfo.processInfo.environment["FUZZ_SEED"] ?? "") ?? 1
        let verbose = ProcessInfo.processInfo.environment["FUZZ_VERBOSE"] != nil
        var corpus: [(schema: String, instance: String, dialect: Dialect)] = []
        for file in try Conformance.loadFiles() {
            for testCase in file.cases where !testCase.tests.isEmpty {
                for dialect in Conformance.dialects where Conformance.isCompatible(testCase.compatibility, with: dialect) {
                    corpus.append((JSONSerializer.serialize(testCase.schema), JSONSerializer.serialize(testCase.tests[0].data), dialect))
                }
            }
        }
        XCTAssertGreaterThan(corpus.count, 1000)
        let limits = ValidationLimits(maxRegexSeconds: 0.05)
        var parsed = 0, validated = 0
        for seed in firstSeed..<(firstSeed + UInt64(cases)) {
            if verbose { print("FUZZ seed \(seed)") }
            var g = SeededGenerator(seed: seed)
            let entry = corpus[g.below(corpus.count)]
            let schemaText = g.below(2) == 0 ? Self.mutate(entry.schema, &g) : entry.schema
            let instanceText = g.below(2) == 0 ? Self.mutate(entry.instance, &g) : entry.instance
            // The parser alone: never traps; what it accepts round-trips.
            for text in [schemaText, instanceText] {
                if let value = try? JSONValue.parse(text) {
                    parsed += 1
                    let again = try JSONValue.parse(JSONSerializer.serialize(value))
                    XCTAssertEqual(again, value, "seed \(seed)")
                }
            }
            guard let schema = try? JSONValue.parse(schemaText), let instance = try? JSONValue.parse(instanceText) else { continue }
            let resolver = SchemaResolver(root: schema, dialect: entry.dialect.schemaDialect)
            let validator = Validator(resolver: resolver, dialect: entry.dialect.schemaDialect, validateFormats: g.below(2) == 0, limits: limits)
            let flag = validator.validate(instance, schema: schema, base: SchemaResolver.defaultBase)
            let checked = try? validator.validateChecked(instance, schema: schema, base: SchemaResolver.defaultBase)
            if let checked { XCTAssertEqual(flag, checked, "seed \(seed)") }
            _ = validator.validateDetailed(instance, schema: schema, base: SchemaResolver.defaultBase)
            validated += 1
        }
        print("FUZZ done: \(cases) cases from seed \(firstSeed), \(parsed) parsed, \(validated) validated")
    }
}
