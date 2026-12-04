import XCTest
@testable import JSONSchema

/// A small deterministic generator (SplitMix64) so failures reproduce by seed.
struct SeededGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
}

enum Generate {
    static let scalars: [Unicode.Scalar] = [
        "a", "Z", "0", " ", "\"", "\\", "/", "\n", "\t", "\u{1}", "\u{1F}", "\u{7F}",
        "\u{E9}", "\u{301}", "\u{FEFF}", "\u{200D}", "\u{1F468}", "\u{10FFFF}", "\u{FFFF}",
        "\u{0660}", "\u{FF11}", "\u{2028}", "\u{2029}", "\u{302E}", "\u{D7FF}", "\u{E000}",
    ]

    static func string(_ g: inout SeededGenerator) -> String {
        var s = String.UnicodeScalarView()
        for _ in 0..<g.below(8) { s.append(g.pick(scalars)) }
        return String(s)
    }

    static func numberText(_ g: inout SeededGenerator) -> String {
        switch g.below(6) {
        case 0: return String(Int(truncatingIfNeeded: g.next()))
        case 1: return String(g.below(1000) - 500)
        case 2: return "\(g.below(100)).\(g.below(1000))"
        case 3: return "-\(g.below(10)).\(g.below(100))e\(g.below(40) - 20)"
        case 4: return "\(g.below(10))E+\(g.below(30))"
        default: return "9007199254740\(990 + g.below(10))"
        }
    }

    static func value(_ g: inout SeededGenerator, depth: Int = 0) -> JSONValue {
        let kind = depth >= 4 ? g.below(4) : g.below(6)
        switch kind {
        case 0: return .null
        case 1: return .bool(g.below(2) == 0)
        case 2:
            let text = numberText(&g)
            return .number(JSONNumber(text: text, double: Double(text) ?? 0))
        case 3: return .string(string(&g))
        case 4: return .array((0..<g.below(5)).map { _ in value(&g, depth: depth + 1) })
        default:
            var seen = Set<ScalarKey>()
            var entries: [(String, JSONValue)] = []
            for _ in 0..<g.below(5) {
                let key = string(&g)
                if seen.insert(ScalarKey(key)).inserted { entries.append((key, value(&g, depth: depth + 1))) }
            }
            return .object(entries)
        }
    }
}

final class PropertyTests: XCTestCase {
    static let cases = Int(ProcessInfo.processInfo.environment["PROPERTY_CASES"] ?? "") ?? 300

    private func validate(_ instance: JSONValue, _ schemaText: String) throws -> Bool {
        let schema = try JSONValue.parse(schemaText)
        let v = Validator(resolver: SchemaResolver(root: schema, dialect: .v2020_12), dialect: .v2020_12)
        return v.validate(instance, schema: schema, base: SchemaResolver.defaultBase)
    }

    func testRoundTripsAndSelfValidation() throws {
        for seed in 1...UInt64(Self.cases) {
            var g = SeededGenerator(seed: seed)
            let value = Generate.value(&g)
            for pretty in [false, true] {
                let text = JSONSerializer.serialize(value, pretty: pretty)
                let reparsed = try JSONValue.parse(text)
                XCTAssertEqual(reparsed, value, "seed \(seed) pretty \(pretty): \(text)")
                XCTAssertEqual(JSONSerializer.serialize(reparsed, pretty: pretty), text, "seed \(seed) not stable")
                XCTAssertEqual(reparsed.hashValue, value.hashValue, "seed \(seed) hash")
            }
            let literal = JSONSerializer.serialize(value)
            XCTAssertTrue(try validate(value, "{\"const\":\(literal)}"), "seed \(seed) const")
            XCTAssertTrue(try validate(value, "{\"enum\":[null,\(literal)]}"), "seed \(seed) enum")
            XCTAssertFalse(try validate(.array([value, value]), "{\"uniqueItems\":true}"), "seed \(seed) unique")
        }
    }

    func testObjectEqualityIgnoresKeyOrder() {
        for seed in 1...UInt64(Self.cases) {
            var g = SeededGenerator(seed: seed)
            guard case .object(let entries) = Generate.value(&g, depth: 4).asObjectOrWrapped(&g) else { continue }
            var shuffled = entries
            for i in shuffled.indices.reversed() where i > 0 { shuffled.swapAt(i, g.below(i + 1)) }
            XCTAssertEqual(JSONValue.object(entries), JSONValue.object(shuffled), "seed \(seed)")
            XCTAssertEqual(JSONValue.object(entries).hashValue, JSONValue.object(shuffled).hashValue, "seed \(seed)")
        }
    }

    func testStringLengthsAreCodePoints() throws {
        for seed in 1...UInt64(Self.cases) {
            var g = SeededGenerator(seed: seed)
            let s = Generate.string(&g)
            let n = s.unicodeScalars.count
            let instance = JSONValue.string(s)
            XCTAssertTrue(try validate(instance, "{\"minLength\":\(n),\"maxLength\":\(n)}"), "seed \(seed)")
            XCTAssertFalse(try validate(instance, "{\"maxLength\":\(n - 1)}") && n > 0, "seed \(seed)")
            XCTAssertFalse(try validate(instance, "{\"minLength\":\(n + 1)}"), "seed \(seed)")
        }
    }

    func testIntegerComparisonAndMultipleOfAgreeWithInt() throws {
        for seed in 1...UInt64(Self.cases) {
            var g = SeededGenerator(seed: seed)
            let a = Int(truncatingIfNeeded: g.next()) / (g.below(2) == 0 ? 1 : 1_000_000)
            var b = Int(truncatingIfNeeded: g.next()) % 1_000_000_000_000_000
            if g.below(3) == 0 { b = g.below(20) - 10 }
            if b == 0 { b = 7 }
            let na = JSONNumber(text: String(a), double: Double(a))
            let nb = JSONNumber(text: String(b), double: Double(b))
            XCTAssertEqual(na.compared(to: nb), a < b ? -1 : (a > b ? 1 : 0), "seed \(seed): \(a) vs \(b)")
            // The same value written another way is equal and hashes the same.
            let alt = JSONNumber(text: a == 0 ? "0.0" : "\(a).0e0", double: Double(a))
            XCTAssertEqual(na, alt, "seed \(seed)")
            XCTAssertEqual(na.hashValue, alt.hashValue, "seed \(seed)")
            XCTAssertEqual(na.isExactMultiple(of: nb), a.remainderReportingOverflow(dividingBy: b).partialValue == 0, "seed \(seed): \(a) / \(b)")
            let viaSchema = try validate(.number(na), "{\"multipleOf\":\(b)}")
            XCTAssertEqual(viaSchema, a.remainderReportingOverflow(dividingBy: b).partialValue == 0, "seed \(seed)")
        }
    }

    func testDecimalMultipleOfAgreesWithScaledIntegers() throws {
        // x = i / 10^k and d = j / 10^k are written as decimals; x is a
        // multiple of d exactly when i is a multiple of j.
        for seed in 1...UInt64(Self.cases) {
            var g = SeededGenerator(seed: seed)
            let k = g.below(6) + 1
            let i = g.below(2_000_000) - 1_000_000
            let j = g.below(2000) + 1
            func decimal(_ n: Int) -> String {
                let digits = String(abs(n)).leftPadded(to: k + 1)
                let split = digits.index(digits.endIndex, offsetBy: -k)
                return (n < 0 ? "-" : "") + digits[..<split] + "." + digits[split...]
            }
            let expected = i % j == 0
            XCTAssertEqual(try validate(.number(JSONNumber(text: decimal(i), double: Double(decimal(i))!)), "{\"multipleOf\":\(decimal(j))}"),
                           expected, "seed \(seed): \(decimal(i)) / \(decimal(j))")
        }
    }
}

private extension String {
    func leftPadded(to n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}

private extension JSONValue {
    func asObjectOrWrapped(_ g: inout SeededGenerator) -> JSONValue {
        if case .object = self { return self }
        return .object((0..<(g.below(6))).map { ("k\($0)", Generate.value(&g, depth: 3)) })
    }
}
