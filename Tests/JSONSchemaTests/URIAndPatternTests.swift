import Foundation
import XCTest
@testable import JSONSchema

final class URIAndPatternTests: XCTestCase {
    /// The examples of RFC 3986, section 5.4, without their fragments.
    func testReferenceResolution() {
        let base = "http://a/b/c/d;p?q"
        let examples = [
            "g:h": "g:h", "g": "http://a/b/c/g", "./g": "http://a/b/c/g", "g/": "http://a/b/c/g/", "/g": "http://a/g",
            "//g": "http://g", "?y": "http://a/b/c/d;p?y", "g?y": "http://a/b/c/g?y", "#s": "http://a/b/c/d;p?q",
            "g#s": "http://a/b/c/g", "g?y#s": "http://a/b/c/g?y", ";x": "http://a/b/c/;x", "g;x": "http://a/b/c/g;x",
            "g;x?y#s": "http://a/b/c/g;x?y", "": "http://a/b/c/d;p?q", ".": "http://a/b/c/", "./": "http://a/b/c/",
            "..": "http://a/b/", "../": "http://a/b/", "../g": "http://a/b/g", "../..": "http://a/", "../../": "http://a/",
            "../../g": "http://a/g", "../../../g": "http://a/g", "../../../../g": "http://a/g", "/./g": "http://a/g",
            "/../g": "http://a/g", "g.": "http://a/b/c/g.", ".g": "http://a/b/c/.g", "g..": "http://a/b/c/g..",
            "..g": "http://a/b/c/..g", "./../g": "http://a/b/g", "./g/.": "http://a/b/c/g/", "g/./h": "http://a/b/c/g/h",
            "g/../h": "http://a/b/c/h", "g;x=1/./y": "http://a/b/c/g;x=1/y", "g;x=1/../y": "http://a/b/c/y",
            "g?y/./x": "http://a/b/c/g?y/./x", "g?y/../x": "http://a/b/c/g?y/../x", "http:g": "http:g",
        ]
        for (reference, expected) in examples {
            XCTAssertEqual(resolveURI(reference, against: base), expected, reference)
        }
        XCTAssertEqual(resolveURI("/c", against: "file:///a/b"), "file:///c")
        XCTAssertEqual(resolveURI("c", against: "file:///a/b"), "file:///a/c")
        // These used to crash.
        XCTAssertEqual(resolveURI("a", against: "http://"), "http:///a")
        XCTAssertEqual(resolveURI("http://", against: "http://"), "http://")
    }

    private func matches(_ pattern: String, _ text: String) -> Bool? {
        guard let translated = ECMAPattern.translate(pattern),
              let regex = try? NSRegularExpression(pattern: translated) else { return nil }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    func testPatternsFollowECMAScript() {
        let cases: [(String, String, Bool)] = [
            ("^abc$", "abc\n", false), ("^abc$", "abc", true), (#"^\d$"#, "٣", false), (#"^\w+$"#, "é", false),
            (#"^\s$"#, "\u{FEFF}", true), (#"^\S$"#, "\u{FEFF}", false), (#"\bé"#, "aé", true), (#"a\b"#, "aé", true),
            (#"^\v$"#, "\u{0B}", true), (#"^\v$"#, "\n", false), (#"^\cA$"#, "\u{01}", true), (#"^[\b]$"#, "\u{08}", true),
            (#"^\u{1F432}$"#, "🐲", true), (#"^\uD83D\uDC32$"#, "🐲", true), ("^🐲*$", "🐲🐲", true), ("^.$", "\u{85}", true),
            ("^.$", "\u{2028}", false), ("[[]", "[", true), ("^[[a]$", "a", true), ("^[a&&b]$", "&", true), ("^[a-]$", "-", true),
            ("^[-a]$", "-", true), (#"^[\w-.]$"#, "-", true), (#"^[\w-.]$"#, ".", true), (#"^[\w-.]$"#, ",", false),
            ("^[^-a]$", "-", false), ("[]", "a", false), ("[^]", "\n", true), ("^[^a]$", "\n", true), ("^[a^]$", "^", true),
            ("^a{2}$", "aa", true), ("^a{2,}?$", "aaa", true), ("^a{,2}$", "a{,2}", true), ("^{$", "{", true), ("^a}$", "a}", true),
            (#"^\{a\}$"#, "{a}", true), (#"^(?<year>\d{4})-\k<year>$"#, "2024-2024", true), (#"^(?<a_1>x)\k<a_1>$"#, "xx", true),
            (#"^(a)\1$"#, "aa", true), (#"^\p{Lu}$"#, "É", true), (#"^\P{Lu}$"#, "É", false), (#"^\p{Script=Greek}$"#, "α", true),
            (#"^\/\-\@$"#, "/-@", true), ("^(?:a|b)+?$", "abab", true), ("(?<!a)b", "ab", false), (#"^[\D]$"#, "٣", true),
            (#"^[^\D]$"#, "3", true), (#"^[ #]$"#, "#", true), (#"^\0$"#, "\u{0}", true), ("^a|b$", "ax", true), ("", "a", true),
        ]
        for (pattern, text, expected) in cases {
            XCTAssertEqual(matches(pattern, text), expected, "\(pattern) on \(text.debugDescription)")
        }
    }

    func testSyntaxThatOnlyICUHasIsRefused() {
        for pattern in [#"\A"#, #"a\z"#, #"\Qa\E"#, #"\h"#, #"\R"#, #"\X"#, #"\a"#, "(?i)a", "(?>a)", "(?#a)", "a++", "a?+", "a{2}+",
                        "a**", #"\u12"#, #"\x1"#, #"\u{110000}"#, #"\c1"#, "(a", "[a", #"\"#, "(?<1a>b)", #"\k<a"#, #"\00"#] {
            XCTAssertNil(matches(pattern, "a"), pattern)
        }
    }

    func testFormatsAcceptOnlyASCIIDigits() {
        let cases: [(String, String)] = [
            ("time", "08:30:06.٣Z"), ("duration", "P٣Y"), ("ipv6", "Ａ::1"), ("uuid", "2EB8AA08-AA98-11EA-B4AA-73B441D1638Ａ"),
            ("color", "#ＡＢＣ"), ("relative-json-pointer", "٣/a"), ("ipv4", "1.1.1.٣"),
        ]
        for (format, text) in cases { XCTAssertFalse(Formats.matches(format, text), "\(format) \(text)") }
    }

    func testPunycodeRoundTrip() {
        for (unicode, encoded) in [("bücher", "bcher-kva"), ("münchen", "mnchen-3ya"), ("他们为什么不说中文", "ihqwcrb4cv8a8dqg056pqjye"),
                                   ("ü", "tda"), ("a\u{10FFFF}b", nil)] as [(String, String?)] {
            let scalars = Array(unicode.unicodeScalars)
            let text = Punycode.encode(scalars)
            if let encoded { XCTAssertEqual(text, encoded) }
            XCTAssertEqual(text.flatMap(Punycode.decode), scalars)
        }
        for hostile in [String(repeating: "9", count: 60), String(repeating: "a", count: 60), "99999999", "-", "", "é"] {
            _ = Punycode.decode(hostile)
        }
    }
}
