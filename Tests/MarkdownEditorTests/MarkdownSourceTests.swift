/*
 * MarkdownSourceTests
 *
 * Markdown read and written line by line: everything comes back as it was, only the enabled syntax means something, and what is
 * written for a changed row reads back as that row.
 */

import XCTest
@testable import MarkdownEditor

final class MarkdownSourceTests: XCTestCase {
    static let writing = MarkdownSyntax(.writing), all = MarkdownSyntax(.standard)

    static let documents = [
        "", "\n", "\n\n", "\n\n\n", "A", "A\n", "A\n\n", "A\n\n\n", "A\nB", "A\n\nB", "A\n\n\nB", "A\n\n\n\nB", "A\n\n\n\n\nB\n\n\n\n\n\n", "\nA", "\n\nA", "\n\n\nA\n",
        "# Title\nBody", "#tag and #more", "# ", "#", "## Two\n\n### Three\n\n###### Six\n\n####### Seven", " # not a title",
        "- a\n- b\n\nEnd", "- a\n- b\nEnd", "- a\n\n- b", "* a\n+ b\n- c", "- ", "-", "- a\n  - b\n\t- c\n    - d", "- [ ] do\n- [x] done", "1. x\n3. y\n3. z", "10. ten",
        "5 * 3 * 2", "2*3*4", "2**3**4", "a * b", "* * *", "***", "---", "snake_case_word and __init__", "@_some_name_ wrote", "¯\\_(ツ)_/¯",
        "_it_ and *it*", "***both***", "**a *b* c** d", "**a** **b**", "**open", "*open", "**a*", "*a**", "** a **", "\\*x\\*", "un*believ*able", "これは**「重要」**です。*強調*も",
        "https://x.com/_a_/*b* and **https://y.com/a_b_**", "[l](u_v_w) and ![p](q.jpg)", "`c * d * e` ~~no~~", "> q\n> *r*\nafter", "```\ncode *x*\n\n\n\nmore\n```", "```\nopen",
        "| a | b |\n|---|---|\n| *c* | d |", "  indented  ", " ", "a  \nb", "👩‍👩‍👧 **👍🏽** e\u{301}", "tabs\there", "a\r\nb\r\n", "x < y & z", "\u{200B}",
    ]

    func testEverythingComesBackAsItWas() {
        for document in Self.documents {
            for syntax in [Self.writing, Self.all] {
                let source = MarkdownSource(document, syntax: syntax)
                XCTAssertEqual(source.markdown, document)
                XCTAssertFalse(source.rows.isEmpty)
                for row in source.rows {
                    for run in row.runs {
                        XCTAssertEqual((row.source as NSString).substring(with: NSRange(location: run.place, length: run.text.utf16.count)), run.text, "of \(document)")
                    }
                }
            }
        }
    }

    func testAnyMixComesBackAsItWas() {
        var random = Seeded(state: 7)
        let pieces = ["a", "word", " ", "  ", "\n", "\n", "\n\n", "*", "**", "_", "- ", "# ", "* ", "1. ", "> ", "`", "```", "~~", "[", "](", ")", "👍🏽", "日本", "\\", "://", "\t", "5"]
        for _ in 0..<4_000 {
            let document = (0..<Int.random(in: 1...14, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
            for syntax in [Self.writing, Self.all] {
                let source = MarkdownSource(document, syntax: syntax)
                XCTAssertEqual(source.markdown, document)
                for row in source.rows {
                    // Written anew it means the same, and then it stays.
                    let written = MarkdownSource.written(row.kind, marker: row.marker, runs: row.runs, syntax: syntax)
                    XCTAssertEqual(written.text, row.text, "of \(document.debugDescription)")
                    let again = MarkdownSource(written.source, syntax: syntax)
                    XCTAssertEqual(again.markdown, written.source)
                }
            }
        }
    }

    private func rows(_ document: String, _ syntax: MarkdownSyntax = writing) -> [String] {
        MarkdownSource(document, syntax: syntax).rows.map { row in
            let runs = row.runs.map { run in
                (run.format.contains(.bold) ? "B" : "") + (run.format.contains(.italic) ? "I" : "") + (run.format.contains(.code) ? "C" : "") + (run.format.contains(.strikethrough) ? "S" : "")
                    + (run.url.map { "<\($0)>" } ?? "") + "(\(run.text))"
            }
            let kind = switch row.kind {
            case .paragraph: "p"
            case .heading(let level): "h\(level)"
            case .bullet: "•"
            case .number: "1"
            case .quote: ">"
            case .code: "`"
            }
            return kind + runs.joined()
        }
    }

    func testRows() {
        XCTAssertEqual(rows("A\n\nB\nC"), ["p(A)", "p(B)", "p(C)"])
        XCTAssertEqual(rows("A\n\n\n\nB"), ["p(A)", "p", "p(B)"])
        XCTAssertEqual(rows("A\n\n"), ["p(A)", "p"])
        XCTAssertEqual(rows("A\n"), ["p(A)"])
        XCTAssertEqual(rows("# T\n## U\n#no"), ["h1(T)", "h2(U)", "p(#no)"])
        XCTAssertEqual(rows("- a\n  * b\n- "), ["•(a)", "•(b)", "•"])
        XCTAssertEqual(rows("- [ ] do"), ["•([ ] do)"])
    }

    func testInlineMarks() {
        XCTAssertEqual(rows("a **b** *c* _d_ ***e***"), ["p(a )B(b)( )I(c)( )I(d)( )BI(e)"])
        XCTAssertEqual(rows("**a *b* c**"), ["pB(a )BI(b)B( c)"])
        XCTAssertEqual(rows("un*believ*able これは**「重要」**です"), ["p(un)I(believ)(able これは)B(「重要」)(です)"])
        for text in ["5 * 3 * 2", "2*3*4", "2**3**4", "snake_case_word", "__init__", "@_name_ said", "a * b", "*open", "** a **", "\\*x\\*", "\\_(ツ)_/", "https://x.com/_a_/b", "~~no~~", "`no`", "[l](u)"] {
            XCTAssertEqual(rows(text), ["p(\(text))"])
        }
    }

    func testSyntaxThatIsntSwitchedOnStaysText() {
        let document = "1. one\n> quote\n```\ncode\n```\n[l](u) `c` ~~s~~"
        XCTAssertEqual(rows(document), ["p(1. one)", "p(> quote)", "p(```)", "p(code)", "p(```)", "p([l](u) `c` ~~s~~)"])
        XCTAssertEqual(rows(document, Self.all), ["1(one)", ">(quote)", "`(code)", "p<u>(l)( )C(c)( )S(s)"])
    }

    func testWhatIsWrittenReadsBackAsWhatItIs() {
        func written(_ runs: [(String, InlineFormatting)], marker: String = "") -> String {
            MarkdownSource.written(.paragraph, marker: marker, runs: runs.map { MarkdownRun(text: $0.0, format: $0.1) }, syntax: Self.writing).source
        }
        XCTAssertEqual(written([("a ", []), ("b", .bold), (" c", [])]), "a **b** c")
        XCTAssertEqual(written([("bold ", .bold), ("next", [])]), "**bold** next")
        XCTAssertEqual(written([("a ", .bold), ("b", [.bold, .italic]), (" c", .bold)]), "**a *b* c**")
        XCTAssertEqual(written([("a ", .bold), ("b", [.bold, .italic]), (" c", .italic)]), "**a** ***b*** *c*")
        XCTAssertEqual(written([("  ", .bold), ("x", [])]), "  x")
        XCTAssertEqual(written([("a", .bold), ("b", .bold)]), "**ab**")
        // No marks can say this one: the words stay, and no mark shows.
        XCTAssertEqual(written([("2", []), ("3", .italic), ("4", [])]), "234")
    }

    func testAnyLookIsWrittenSoThatNoMarkShows() {
        var random = Seeded(state: 11)
        let words = ["a", "word ", " and", " ", "日本", "👍", "it's", "1"], looks: [InlineFormatting] = [[], [], .bold, .italic, [.bold, .italic]]
        for _ in 0..<4_000 {
            let runs = (0..<Int.random(in: 1...6, using: &random)).map { _ in MarkdownRun(text: words.randomElement(using: &random)!, format: looks.randomElement(using: &random)!) }
            let row = MarkdownSource.written(.paragraph, marker: "", runs: runs, syntax: Self.writing)
            let read = MarkdownSource(row.source, syntax: Self.writing).rows[0]
            XCTAssertEqual(read.text, runs.map(\.text).joined(), "of \(row.source)")
            XCTAssertEqual(MarkdownRun.merged(read.runs), MarkdownRun.merged(row.runs))
        }
    }
}

/// The same numbers on every run.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }

    func testPlainText() {
        func plain(_ markdown: String, _ features: MarkdownFeatureSet = .writing) -> String { MarkdownDocument(content: markdown).plainText(features: features) }
        XCTAssertEqual(plain("# One\n\n- **two** *three*\n* _four_\n\n\n2 * 3 * 4"), "One\n\ntwo three\nfour\n\n\n2 * 3 * 4")
        XCTAssertEqual(plain("[l](u) `c` > *open"), "[l](u) `c` > *open")
        XCTAssertEqual(plain("[l](u) `c`\n\n> q\n\n1. n", .standard), "l c\n\nq\n\nn")
        XCTAssertEqual(plain(""), "")
    }
}
