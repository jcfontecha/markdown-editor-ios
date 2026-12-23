import XCTest
@testable import MarkdownEditor

/// What typing does to a page, without a text view. `|` is the caret, and with a second one the selection.
final class MarkdownPageTests: XCTestCase {
    private static let writing = MarkdownSyntax(.writing)

    /// The page as Markdown, with the caret in it.
    private func after(_ page: String, syntax: MarkdownSyntax = writing, _ change: (inout MarkdownPage) -> Bool, file: StaticString = #filePath, line: UInt = #line) -> String {
        var (rows, spots): ([MarkdownRow], [MarkdownPage.Spot]) = ([], [])
        let source = MarkdownSource(page.replacingOccurrences(of: "|", with: "\u{1}"), syntax: syntax)
        for (index, row) in source.rows.enumerated() {
            var text = row.source, runs = row.text
            while let place = runs.firstIndex(of: "\u{1}") {
                spots.append(.init(row: index, offset: runs[..<place].utf16.count))
                runs.remove(at: place)
                text.remove(at: text.firstIndex(of: "\u{1}")!)
            }
            var clean = text == row.source ? row : MarkdownSource.row(text, syntax: syntax)
            clean.gap = row.gap
            rows.append(clean)
        }
        var now = MarkdownPage(rows: rows, anchor: spots[0], focus: spots.last!, syntax: syntax)
        XCTAssertTrue(change(&now), file: file, line: line)
        let written = MarkdownSource(head: source.head, rows: now.rows).markdown
        XCTAssertEqual(MarkdownSource(written, syntax: syntax).rows.map(\.kind), now.rows.map(\.kind), "reads back as the same lines", file: file, line: line)
        XCTAssertEqual(now.anchor, now.focus, file: file, line: line)
        // The caret, in the words of its line.
        let row = now.rows[now.anchor.row], words = String(decoding: Array(row.text.utf16).prefix(now.anchor.offset), as: UTF16.self) + "|"
        return written + " @\(now.anchor.row):" + words
    }

    func testReturn() {
        XCTAssertEqual(after("one| two") { $0.breakLine() }, "one\n\n two @1:|")
        XCTAssertEqual(after("one|") { $0.breakLine() }, "one\n\n @1:|")
        XCTAssertEqual(after("|one") { $0.breakLine() }, "\n\none @1:|")
        XCTAssertEqual(after("one|\ntwo") { $0.breakLine() }, "one\n\n\n\ntwo @1:|")
        XCTAssertEqual(after("one| 1\ntwo") { $0.breakLine() }, "one\n\n 1\ntwo @1:|")
        XCTAssertEqual(after("one|\n\ntwo") { $0.breakLine(isClose: true) }, "one\n\n\n\ntwo @1:|")
        XCTAssertEqual(after("one| 1\n\ntwo") { $0.breakLine(isClose: true) }, "one\n 1\n\ntwo @1:|")
        XCTAssertEqual(after("# Ti|tle\n\none") { $0.breakLine() }, "# Ti\n\ntle\n\none @1:|")
        XCTAssertEqual(after("# |Title\none") { $0.breakLine() }, "\n\n# Title\none @1:|")
        XCTAssertEqual(after("a **bo|ld** b") { $0.breakLine() }, "a **bo**\n\n**ld** b @1:|")
        XCTAssertEqual(after("on|e tw|o") { $0.breakLine() }, "on\n\no @1:|")
        XCTAssertEqual(after("on|e\n\nmid\n\ntw|o") { $0.breakLine() }, "on\n\no @1:|")
    }

    func testReturnInAList() {
        XCTAssertEqual(after("* on|e\n* two") { $0.breakLine() }, "* on\n* e\n* two @1:|")
        XCTAssertEqual(after("- one|\n\nafter") { $0.breakLine() }, "- one\n- \n\nafter @1:|")
        XCTAssertEqual(after("- one\n- |\n\nafter") { $0.breakLine() }, "- one\n\n\n\nafter @1:|")
        XCTAssertEqual(after("- one\n- |") { $0.breakLine() }, "- one\n\n @1:|")
        XCTAssertEqual(after("- one\n- |\n- two") { $0.breakLine() }, "- one\n\n\n\n- two @1:|")
        XCTAssertEqual(after("1. one|\n2. two\n3. three", syntax: .init(.standard)) { $0.breakLine() }, "1. one\n2. \n3. two\n4. three @1:|")
        XCTAssertEqual(after("- |one") { $0.breakLine() }, "- \n- one @1:|")
    }

    func testBackspaceAtTheStartOfALine() {
        XCTAssertEqual(after("a\n\n## |Title\nb") { $0.joinBack() }, "a\n\nTitle\nb @1:|")
        XCTAssertEqual(after("- a\n- |b\n- c") { $0.joinBack() }, "- a\n\nb\n\n- c @1:|")
        XCTAssertEqual(after("a\n\n|b\n\nc") { $0.joinBack() }, "ab\n\nc @0:a|")
        XCTAssertEqual(after("a\n|b\n\nc") { $0.joinBack() }, "ab\n\nc @0:a|")
        XCTAssertEqual(after("- a\n\n|b") { $0.joinBack() }, "- ab @0:a|")
        XCTAssertEqual(after("a\n\n\n\n|b\nc") { $0.joinBack() }, "a\n\nb\nc @1:|")
        XCTAssertEqual(after("a __x__ *y*\n\n|") { $0.joinBack() }, "a __x__ *y* @0:a __x__ y|")
        XCTAssertEqual(after("|a") { $0.joinBack() }, "a @0:|")
    }

    func testDeletingOverLines() {
        XCTAssertEqual(after("# O|ne\n\ntwo\n\nth|ree") { $0.removeRows() }, "# Oree @0:O|")
        XCTAssertEqual(after("|one\n\ntwo|\n\nthree") { $0.removeRows() }, "\n\nthree @0:|")
    }

    func testButtons() {
        XCTAssertEqual(after("o|ne\n\ntwo") { $0.set(.heading(1)) }, "# one\n\ntwo @0:o|")
        XCTAssertEqual(after("# o|ne") { $0.set(.heading(1)) }, "one @0:o|")
        XCTAssertEqual(after("## o|ne") { $0.set(.heading(1)) }, "# one @0:o|")
        XCTAssertEqual(after("+ one\n\nt|wo\n\nthree") { $0.set(.bullet) }, "+ one\n+ two\n\nthree @1:t|")
        XCTAssertEqual(after("- one\n- t|wo\n- three") { $0.set(.bullet) }, "- one\n\ntwo\n\n- three @1:t|")
        XCTAssertEqual(after("- one\n- t|wo\n- three") { $0.set(.heading(2)) }, "- one\n\n## two\n\n- three @1:t|")
        XCTAssertEqual(after("|") { $0.set(.bullet) }, "-  @0:|")
        XCTAssertEqual(after("1. a\n2. b|\n3. c\n", syntax: .init(.standard)) { $0.set(.paragraph) }, "1. a\n\nb\n\n3. c\n @1:b|")
        var page = MarkdownPage(rows: MarkdownSource("a\n\n\n\nb\n\n- c", syntax: Self.writing).rows, anchor: .init(row: 0, offset: 0), focus: .init(row: 3, offset: 1), syntax: Self.writing)
        XCTAssertTrue(page.set(.bullet))
        XCTAssertEqual(MarkdownSource(head: "", rows: page.rows).markdown, "- a\n\n\n\n- b\n- c")
        XCTAssertTrue(page.set(.bullet))
        XCTAssertEqual(MarkdownSource(head: "", rows: page.rows).markdown, "a\n\n\n\nb\n\nc")
    }

    func testTheFirstOfTwoMarksTypedLast() {
        var page = MarkdownPage(rows: [MarkdownSource.written(.bullet, marker: "- ", runs: [MarkdownRun(text: "a **bold** b")], syntax: Self.writing)], anchor: .init(row: 0, offset: 4), focus: .init(row: 0, offset: 4), syntax: Self.writing)
        XCTAssertTrue(page.readMarks())
        XCTAssertEqual(page.rows[0].runs.map(\.text), ["a ", "bold", " b"])
        XCTAssertEqual(page.anchor, .init(row: 0, offset: 2))
    }

    /// Typed text isn't read until its last mark is there, so these go letter by letter.
    func testMarksAreReadWhenTheyAreDone() {
        func typed(_ text: String) -> String {
            var page = MarkdownPage(rows: [MarkdownRow()], anchor: .init(row: 0, offset: 0), focus: .init(row: 0, offset: 0), syntax: Self.writing), looks: [String] = []
            for letter in text {
                let (before, after) = MarkdownPage.split(page.rows[0], at: page.start.offset)
                page.rows[0] = MarkdownSource.written(page.rows[0].kind, marker: page.rows[0].marker, runs: before + [MarkdownRun(text: String(letter))] + after, syntax: Self.writing)
                page.anchor.offset += letter.utf16.count
                page.focus = page.anchor
                if letter == " " ? page.readMarker() : "*_".contains(letter) && page.readMarks() { looks.append(String(letter)) }
            }
            return "\(looks.joined()) \(page.rows[0].kind) " + page.rows[0].runs.map { "\($0.format.rawValue):\($0.text)" }.joined(separator: "|")
        }
        XCTAssertEqual(typed("a **b** c"), "* paragraph 0:a |1:b|0: c")
        XCTAssertEqual(typed("a *b* c"), "* paragraph 0:a |2:b|0: c")
        XCTAssertEqual(typed("a ***b*** c"), "* paragraph 0:a |3:b|0: c")
        XCTAssertEqual(typed("- _b_"), " _ bullet 2:b")
        XCTAssertEqual(typed("## b"), "  heading(2) 0:b")
        XCTAssertEqual(typed("5 * 3 * 2 snake_case_name @_me_"), " paragraph 0:5 * 3 * 2 snake_case_name @_me_")
        XCTAssertEqual(typed("1. b"), " paragraph 0:1. b")
    }

    func testPaste() {
        func paste(_ page: String, _ text: String) -> String { after(page) { $0.paste(text); return true } }
        XCTAssertEqual(paste("a | b", "x"), "a x b @0:a x|")
        XCTAssertEqual(paste("a | b", "**x** y"), "a **x** y b @0:a x y|")
        XCTAssertEqual(paste("- a|", "1\r\n2"), "- a1\n2 @1:2|")
        XCTAssertEqual(paste("|", "# T\n\n* a\n* b\n"), "# T\n\n* a\n* b @2:b|")
        XCTAssertEqual(paste("a| z\nlast", "x\n\ny"), "ax\n\ny z\nlast @1:y|")
        XCTAssertEqual(paste("a|", "- x"), "a- x @0:a- x|")
        XCTAssertEqual(paste("- |", "- x\n- y"), "- x\n- y @1:y|")
        XCTAssertEqual(paste("a|b", "- x\n- y\n"), "a\n\n- x\n- y\n\nb @2:y|")
        XCTAssertEqual(paste("one |two| three", ""), "one  three @0:one |")
        XCTAssertEqual(paste("a\n\n|b\n\nc|\n\nd", "https://a.b/x_y_z"), "a\n\nhttps://a.b/x_y_z\n\nd @1:https://a.b/x_y_z|")
    }

    func testCopy() {
        func copied(_ page: String, _ from: (Int, Int), _ to: (Int, Int)) -> [String] {
            let selected = MarkdownPage(rows: MarkdownSource(page, syntax: Self.writing).rows, anchor: .init(row: from.0, offset: from.1), focus: .init(row: to.0, offset: to.1), syntax: Self.writing).selected
            return [selected.markdown, selected.words]
        }
        XCTAssertEqual(copied("# Title\n\na **bold** one\n- x", (0, 2), (1, 6)), ["tle\n\na **bold**", "tle\n\na bold"])
        XCTAssertEqual(copied("# Title\n\n* __a__\n* b", (0, 0), (2, 1)), ["# Title\n\n* __a__\n* b", "Title\n\n* __a__\n* b"])
        XCTAssertEqual(copied("a **bold** one", (0, 3), (0, 5)), ["**ol**", "ol"])
    }

    /// Whatever is done, the page reads back as the lines it has, and lines that weren't touched are the same to the letter.
    func testAnythingDoneReadsBackAsItIs() {
        var random = Seeded(state: 11)
        let lines = ["one two", "# Title", "### *h*", "- a", "* **b**", "  - c", "", "2 * 3 * 4", "_x_ y", "+ ", "日本語 *です*", "👩‍👩‍👧 z", "1. n", "> q", "**a *b* c**"]
        for syntax in [Self.writing, MarkdownSyntax([.writing, .lists])] {
            for _ in 0..<3_000 {
                let page = (0..<Int.random(in: 1...6, using: &random)).map { _ in lines.randomElement(using: &random)! }.joined(separator: ["\n", "\n\n", "\n\n\n"].randomElement(using: &random)!)
                let source = MarkdownSource(page, syntax: syntax)
                func spot() -> MarkdownPage.Spot {
                    let row = Int.random(in: 0..<source.rows.count, using: &random), text = source.rows[row].text
                    return .init(row: row, offset: text.isEmpty ? 0 : text[..<text.indices.randomElement(using: &random)!].utf16.count)
                }
                let anchor = spot()
                var now = MarkdownPage(rows: source.rows, anchor: anchor, focus: Bool.random(using: &random) ? anchor : spot(), syntax: syntax)
                let (first, last) = (now.start.row, now.end.row), what = Int.random(in: 0..<7, using: &random)
                switch what {
                case 0: _ = now.breakLine()
                case 1: _ = now.joinBack()
                case 2: _ = now.removeRows()
                case 3: _ = now.set(.bullet)
                case 4: _ = now.set(.heading(1))
                case 5: now.paste(lines.shuffled(using: &random).prefix(3).joined(separator: "\n"))
                default: now.paste("x")
                }
                let written = MarkdownSource(head: source.head, rows: now.rows).markdown, read = MarkdownSource(written, syntax: syntax)
                XCTAssertEqual(read.rows.map(\.kind), now.rows.map(\.kind), "\(what) \(page.debugDescription) \(written.debugDescription)")
                XCTAssertEqual(read.rows.map(\.source), now.rows.map(\.source), "\(what) \(page.debugDescription) \(written.debugDescription)")
                XCTAssertEqual(now.rows.prefix(max(0, first - 1)), source.rows.prefix(max(0, first - 1)), "\(what)")
                if !syntax.numbers { XCTAssertEqual(now.rows.suffix(source.rows.count - last - 1), source.rows.suffix(source.rows.count - last - 1), "\(what)") }
                XCTAssertTrue(now.rows.indices.contains(now.anchor.row) && now.anchor.offset <= now.rows[now.anchor.row].text.utf16.count)
            }
        }
    }
}
