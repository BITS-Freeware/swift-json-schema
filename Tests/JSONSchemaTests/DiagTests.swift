import Foundation
import XCTest
@testable import JSONSchema

final class DiagTests: XCTestCase {
    /// Every vendored test file parses. The conformance test would fail too,
    /// but without naming the file.
    func testEveryVendoredFileParses() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Conformance/tests")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 50)
        for url in files {
            XCTAssertNoThrow(try JSONValue.parse(String(contentsOf: url, encoding: .utf8)), url.lastPathComponent)
        }
    }
}
