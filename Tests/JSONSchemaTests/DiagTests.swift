import XCTest
import Foundation
@testable import JSONSchema

final class DiagTests: XCTestCase {
    func testFindFailingFile() throws {
        let fm = FileManager.default
        let base = #file
        // Conformance dir is a sibling of this test file.
        let testDir = URL(fileURLWithPath: base).deletingLastPathComponent()
        let conformance = testDir.appendingPathComponent("Conformance/tests")
        let files = fm.enumerator(at: conformance,
            includingPropertiesForKeys: nil,
            options: [], errorHandler: nil)!.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for url in files {
            let text = try String(contentsOf: url, encoding: .utf8)
            do {
                _ = try JSONValue.parse(text)
            } catch {
                print("FAIL \(url.lastPathComponent): \(error)")
                // Print the offending line and column context.
                let lines = text.components(separatedBy: "\n")
                if let e = (error as? JSONParseError) {
                    let ln = e.line
                    if ln <= lines.count {
                        print("  line \(ln): \(lines[ln-1])")
                    }
                }
                break
            }
        }
    }
}
