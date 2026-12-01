import Foundation
import XCTest
import JSONSchema

/// One test case from the vendored suite.
struct ConformanceCase {
    let description: String
    let compatibility: String?
    let tags: [String]
    let schema: JSONValue
    let externalSchemas: [String: JSONValue]
    let tests: [(description: String, data: JSONValue, valid: Bool)]
}

/// One test file from the vendored suite.
struct ConformanceFile {
    let name: String
    let optional: Bool
    let cases: [ConformanceCase]
}

/// A dialect to run the suite against.
struct Dialect: Equatable {
    let name: String
    /// The numeric version used by `compatibility` markers.
    let version: Int

    /// The library dialect this test dialect maps to.
    var schemaDialect: SchemaDialect {
        switch version {
        case 7: return .draft07
        case 2019: return .v2019_09
        default: return .v2020_12
        }
    }
}

enum Conformance {
    static let dialects: [Dialect] = [
        Dialect(name: "draft-07", version: 7),
        Dialect(name: "2019-09", version: 2019),
        Dialect(name: "2020-12", version: 2020),
    ]

    /// Tags this implementation does not (yet) provide; cases carrying them
    /// are skipped.
    static let unsupportedTags: Set<String> = [
    ]

    /// Loads all test files from the bundled `Conformance` resource.
    static func loadFiles() throws -> [ConformanceFile] {
        guard let root = Bundle.module.url(forResource: "Conformance", withExtension: nil) else {
            throw ConformanceError.missingResource
        }
        let testsDir = root.appendingPathComponent("tests")
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: testsDir, includingPropertiesForKeys: nil) else {
            throw ConformanceError.missingResource
        }
        var files: [ConformanceFile] = []
        for url in entries where url.pathExtension == "json" {
            let optional = url.deletingLastPathComponent() != testsDir
            files.append(try loadFile(at: url, optional: optional))
        }
        // The `optional/` subdirectory holds tests that are explicitly optional
        // (e.g. the format-assertion vocabulary). Load them too, flagged as
        // optional so the report marks them.
        let optionalDir = testsDir.appendingPathComponent("optional")
        if let optEntries = try? fm.contentsOfDirectory(at: optionalDir, includingPropertiesForKeys: nil) {
            for url in optEntries where url.pathExtension == "json" {
                files.append(try loadFile(at: url, optional: true))
            }
        }
        return files.sorted { $0.name < $1.name }
    }

    static func loadFile(at url: URL, optional: Bool) throws -> ConformanceFile {
        let data = try Data(contentsOf: url)
        let value = try JSONParser().parse(String(decoding: data, as: UTF8.self))
        guard case .object(let entries) = value else {
            throw ConformanceError.badFile(url.lastPathComponent)
        }
        func field(_ name: String) -> JSONValue? {
            for entry in entries where entry.0 == name { return entry.1 }
            return nil
        }
        guard case .array(let casesArray)? = field("tests") else {
            throw ConformanceError.badFile(url.lastPathComponent)
        }
        var cases: [ConformanceCase] = []
        for caseValue in casesArray {
            guard case .object(let caseEntries) = caseValue else {
                throw ConformanceError.badFile(url.lastPathComponent)
            }
            func caseField(_ name: String) -> JSONValue? {
                for entry in caseEntries where entry.0 == name { return entry.1 }
                return nil
            }
            guard let schema = caseField("schema") else {
                throw ConformanceError.badFile(url.lastPathComponent)
            }
            var external: [String: JSONValue] = [:]
            if case .object(let extEntries)? = caseField("externalSchemas") {
                for (uri, extSchema) in extEntries { external[uri] = extSchema }
            }
            var tags: [String] = []
            if case .array(let tagValues)? = caseField("tags") {
                for case .string(let tag) in tagValues { tags.append(tag) }
            }
            var tests: [(String, JSONValue, Bool)] = []
            if case .array(let testValues)? = caseField("tests") {
                for testValue in testValues {
                    guard case .object(let testEntries) = testValue else {
                        throw ConformanceError.badFile(url.lastPathComponent)
                    }
                    func testField(_ name: String) -> JSONValue? {
                        for entry in testEntries where entry.0 == name { return entry.1 }
                        return nil
                    }
                    guard case .bool(let expected)? = testField("valid") else {
                        throw ConformanceError.badFile(url.lastPathComponent)
                    }
                    let desc: String
                    if case .string(let s)? = testField("description") { desc = s } else { desc = "" }
                    tests.append((desc, testField("data")!, expected))
                }
            }
            let compatibility: String?
            if case .string(let s)? = caseField("compatibility") { compatibility = s } else { compatibility = nil }
            let desc: String
            if case .string(let s)? = caseField("description") { desc = s } else { desc = "" }
            cases.append(ConformanceCase(
                description: desc,
                compatibility: compatibility,
                tags: tags,
                schema: schema,
                externalSchemas: external,
                tests: tests.map { ($0.0, $0.1, $0.2) }
            ))
        }
        return ConformanceFile(name: url.lastPathComponent, optional: optional, cases: cases)
    }

    /// Whether a test case applies to a dialect, per the suite's
    /// compatibility-matching pseudocode.
    static func isCompatible(_ compatibility: String?, with dialect: Dialect) -> Bool {
        guard let compatibility else { return true }
        var isValid = true
        for constraint in compatibility.split(separator: ",") {
            let constraint = String(constraint)
            let (op, versionText): (String, String)
            if constraint.hasPrefix("<=") {
                (op, versionText) = ("<=", String(constraint.dropFirst(2)))
            } else if constraint.hasPrefix("=") {
                (op, versionText) = ("=", String(constraint.dropFirst(1)))
            } else {
                (op, versionText) = ("", constraint)
            }
            guard let version = Int(versionText) else { return false }
            switch op {
            case "": isValid = dialect.version >= version
            case "<=": isValid = dialect.version <= version
            case "=": isValid = dialect.version == version
            default: isValid = false
            }
            if dialect.version <= version { break }
        }
        return isValid
    }

    /// Runs the whole suite and returns a report string.
    static func run() throws -> String {
        let files = try loadFiles()
        var lines: [String] = []
        lines.append("JSON Schema Test Suite (vendored) — conformance report")
        var grandTotal = 0
        var grandPassed = 0
        for file in files {
            for dialect in dialects {
                var total = 0
                var passed = 0
                for testCase in file.cases {
                    guard isCompatible(testCase.compatibility, with: dialect) else { continue }
                    if testCase.tags.contains(where: unsupportedTags.contains) { continue }
                    // `format` is an assertion when the case is tagged
                    // `format-assertion`, or when the schema's metaschema
                    // enables the format-assertion vocabulary (the
                    // format-assertion.json optional file uses a custom
                    // metaschema rather than a tag). Otherwise `format` is an
                    // annotation.
                    let resolver = SchemaResolver(root: testCase.schema, external: testCase.externalSchemas, dialect: dialect.schemaDialect)
                    let assertFormats = testCase.tags.contains("format-assertion") || resolver.formatAssertionEnabled(root: testCase.schema)
                    let validator = Validator(resolver: resolver, dialect: dialect.schemaDialect, validateFormats: assertFormats)
                    for test in testCase.tests {
                        total += 1
                        let actual = validator.validate(test.data, schema: testCase.schema, base: SchemaResolver.defaultBase)
                        if actual == test.valid { passed += 1 }
                    }
                }
                if total > 0 {
                    grandTotal += total
                    grandPassed += passed
                    let mark = file.optional ? " (optional)" : ""
                    let label = file.name.padding(toLength: 40, withPad: " ", startingAt: 0)
                    lines.append("\(label) \(dialect.name): \(passed)/\(total) passed\(mark)")
                }
            }
        }
        lines.append("")
        lines.append("TOTAL: \(grandPassed)/\(grandTotal) passed")
        return lines.joined(separator: "\n")
    }
}

enum ConformanceError: Error, CustomStringConvertible {
    case missingResource
    case badFile(String)

    var description: String {
        switch self {
        case .missingResource: return "Conformance resource not found in bundle"
        case .badFile(let name): return "Malformed conformance file: \(name)"
        }
    }
}

final class ConformanceRunner: XCTestCase {
    func testConformance() throws {
        let report = try Conformance.run()
        print(report)
        // Strict mode (set by scripts/check.sh once milestones require it):
        // CONFORMANCE_STRICT="ref.json,allOf.json" makes any failure in the
        // listed files fail the test.
        if let strict = ProcessInfo.processInfo.environment["CONFORMANCE_STRICT"],
           !strict.isEmpty {
            let required = strict.split(separator: ",").map { String($0.trimmingCharacters(in: .whitespaces)) }
            let failures = try Conformance.failures(in: required)
            if !failures.isEmpty {
                XCTFail("Required files have failures:\n" + failures.joined(separator: "\n"))
            }
        }
    }
}

extension Conformance {
    /// Returns one line per failing test in the given files (across all
    /// dialects). Empty when everything passes.
    static func failures(in requiredFiles: [String]) throws -> [String] {
        let files = try loadFiles()
        var lines: [String] = []
        for file in files where requiredFiles.contains(file.name) {
            for dialect in dialects {
                for testCase in file.cases {
                    guard isCompatible(testCase.compatibility, with: dialect) else { continue }
                    if testCase.tags.contains(where: unsupportedTags.contains) { continue }
                    let assertFormats = testCase.tags.contains("format-assertion")
                    let resolver = SchemaResolver(root: testCase.schema, external: testCase.externalSchemas, dialect: dialect.schemaDialect)
                    let validator = Validator(resolver: resolver, dialect: dialect.schemaDialect, validateFormats: assertFormats)
                    for test in testCase.tests {
                        let actual = validator.validate(test.data, schema: testCase.schema, base: SchemaResolver.defaultBase)
                        if actual != test.valid {
                            lines.append("\(file.name) [\(dialect.name)] \(testCase.description) / \(test.description): expected \(test.valid), got \(actual)")
                        }
                    }
                }
            }
        }
        return lines
    }
}
