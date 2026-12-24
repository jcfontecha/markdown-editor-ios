import UIKit
import XCTest
@testable import Lexical
@testable import MarkdownEditor

/// The caret, the ends of a selection and its highlight are as high as the letters, whatever room the lines and the paragraphs have.
@MainActor
final class SelectionHeightTests: XCTestCase {
    private var window: UIWindow!
    private var editor: MarkdownEditorContentView!
    private var view: UITextView { editor.textView }

    private static let page = """
    # Big title

    The first paragraph is long enough to go over several lines of the page, with **bold** and *slanted* words, before it comes to its close.

    Second one here.
    Straight below.

    - Apples
    - Pears

    ## Smaller title

    The end
    """

    override func tearDown() async throws { window?.isHidden = true; window = nil; editor = nil }

    /// Lines higher than their letters, and room below every paragraph.
    private static func theme(scale: CGFloat) -> MarkdownTheme {
        func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: size * scale, weight: weight) }
        let small = font(20, .semibold)
        return MarkdownTheme(
            typography: .init(
                body: font(20), h1: font(27, .semibold), h2: font(22, .semibold), h3: small, h4: small, h5: small, code: font(20),
                bodyLineHeight: 30 * scale, headingLineHeights: [33, 30, 30, 30, 30].map { $0 * scale }, tracking: -0.021),
            colors: .default,
            spacing: .init(
                lineSpacing: 0, paragraphSpacing: 14, headingSpacing: 14, listSpacing: 14, listItemSpacing: 6, paragraphSpacingBefore: 0,
                headingSpacingBefore: 0, listSpacingBefore: 0, listBulletMargin: 4, listBulletTextSpacing: 18, indentSize: 22, bulletSizeIncrease: 0,
                bulletWeight: .regular, bulletVerticalOffset: 0, cursorHeightMultiplier: 1, cursorVerticalOffset: 0, bulletDiameter: 5 * scale))
    }

    private func make(_ markdown: String, scale: CGFloat = 1, theme: MarkdownTheme? = nil, source: EditorBehavior.SourceFormatting = .preserved) {
        window?.isHidden = true
        editor = MarkdownEditorContentView(configuration: .init(
            theme: theme ?? Self.theme(scale: scale), features: source == .preserved ? .writing : .standard,
            behavior: .init(autoSave: false, autoCorrection: true, smartQuotes: true, returnKeyBehavior: .smart, startWithTitle: false, sourceFormatting: source),
            commandBar: .init([])))
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 2_000))
        editor.frame = window.bounds
        window.addSubview(editor)
        window.isHidden = false
        view.textContainerInset = UIEdgeInsets(top: 40, left: 26, bottom: 24, right: 26)
        XCTAssertNotNil(editor.loadMarkdown(MarkdownDocument(content: markdown)).value)
        view.becomeFirstResponder()
        editor.layoutIfNeeded()
    }

    // MARK: - Measuring

    private func range(_ words: String, line: UInt = #line) -> NSRange {
        let range = (view.text as NSString).range(of: words)
        XCTAssertNotEqual(range.location, NSNotFound, words, line: line)
        return range
    }

    private func caret(_ location: Int) -> CGRect {
        view.selectedRange = NSRange(location: location, length: 0)
        return view.caretRect(for: view.selectedTextRange!.start)
    }

    /// Where the letters of a character are, from the top of its line and the measures of the theme.
    private func letters(at location: Int, scale: CGFloat = 1) -> ClosedRange<CGFloat> {
        let font = view.textStorage.attribute(.font, at: location, effectiveRange: nil) as! UIFont
        let layout = view.layoutManager
        let line = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: location), effectiveRange: nil)
        let lineHeight: CGFloat = (font.pointSize == 27 * scale ? 33 : 30) * scale
        let top = view.textContainerInset.top + line.minY + (lineHeight - (font.ascender - font.descender)) / 2
        return top...(top + font.ascender - font.descender)
    }

    /// The highlight, and the ends that the handles are drawn at.
    private func selection(_ range: NSRange) -> (highlight: [CGRect], start: CGRect?, end: CGRect?) {
        view.selectedRange = range
        let rects = view.selectionRects(for: view.selectedTextRange!)
        return (rects.map(\.rect).filter { $0.width > 0 }, rects.first(where: \.containsStart)?.rect, rects.last(where: \.containsEnd)?.rect)
    }

    private func assert(_ rect: CGRect?, isAt letters: ClosedRange<CGFloat>, _ message: String, line: UInt = #line) {
        guard let rect else { return XCTFail("nothing at \(message)", line: line) }
        XCTAssertEqual(rect.minY, letters.lowerBound, accuracy: 0.5, "top: \(message)", line: line)
        XCTAssertEqual(rect.maxY, letters.upperBound, accuracy: 0.5, "bottom: \(message)", line: line)
    }

    // MARK: - On words

    func testTheCaretAndAWordsHighlightAreAsHighAsTheLetters() {
        for scale: CGFloat in [0.85, 1, 1.35, 1.7] {
            make(Self.page, scale: scale)
            // A heading; the first, a middle and the last line of a paragraph; bold and slanted; around a line break; a list; the end.
            for word in ["Big", "title", "first", "enough", "bold", "slanted", "close.", "Second", "here.", "Straight", "below.", "Apples", "Pears", "Smaller", "The end"] {
                let range = range(word), letters = letters(at: range.location, scale: scale), name = "\(word) at \(scale)"
                assert(caret(range.location + 1), isAt: letters, "caret in \(name)")
                if range.upperBound == view.text.utf16.count || (view.text as NSString).character(at: range.upperBound) == 10 {
                    assert(caret(range.upperBound), isAt: letters, "caret after \(name)")
                }
                let selection = selection(range)
                XCTAssertEqual(selection.highlight.count, 1, name)
                assert(selection.highlight.first, isAt: letters, "highlight of \(name)")
                assert(selection.start, isAt: letters, "start of \(name)")
                assert(selection.end, isAt: letters, "end of \(name)")
                XCTAssertEqual(selection.start?.midX ?? 0, selection.highlight.first?.minX ?? 0, accuracy: 1.5, name)
                XCTAssertEqual(selection.end?.midX ?? 0, selection.highlight.first?.maxX ?? 0, accuracy: 1.5, name)
            }
        }
    }

    func testMeasuringDoesNotMoveTheText() {
        make(Self.page)
        func lines() -> [CGRect] {
            var lines: [CGRect] = []
            view.layoutManager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: view.layoutManager.numberOfGlyphs)) { rect, used, _, _, _ in lines += [rect, used] }
            return lines
        }
        let before = lines()
        _ = selection(NSRange(location: 0, length: view.text.utf16.count))
        _ = caret(range("Straight").location)
        XCTAssertEqual(lines(), before)
        // The title is 33 high, every other line 30, and the room below a paragraph is 14.
        XCTAssertEqual(before[0].height, 33 + 14, accuracy: 0.5)
        XCTAssertEqual(before[2].minY, 33 + 14, accuracy: 0.5)
        XCTAssertEqual(before[4].minY - before[2].minY, 30, accuracy: 0.5)
    }

    // MARK: - Over lines

    func testAHighlightOverSeveralLinesHasNoGapsInAParagraph() {
        make(Self.page)
        let words = NSUnionRange(range("first"), range("close."))
        let (highlight, start, end) = selection(words)
        let first = letters(at: words.location), last = letters(at: words.upperBound - 1)
        assert(start, isAt: first, "start")
        assert(end, isAt: last, "end")
        XCTAssertEqual(highlight.map(\.minY).min()!, first.lowerBound, accuracy: 0.5)
        XCTAssertEqual(highlight.map(\.maxY).max()!, last.upperBound, accuracy: 0.5)
        var bottom = first.lowerBound
        for rect in highlight.sorted(by: { $0.minY < $1.minY }) {
            XCTAssertLessThanOrEqual(rect.minY, bottom + 0.5)
            bottom = max(bottom, rect.maxY)
        }
    }

    func testAHighlightLeavesTheRoomBetweenParagraphsOut() {
        make(Self.page)
        for (one, other) in [("title", "first"), ("close.", "Second"), ("below.", "Apples"), ("Apples", "Pears"), ("Pears", "Smaller"), ("Smaller", "The end")] {
            let above = range(one), below = range(other)
            let (highlight, start, end) = selection(NSUnionRange(above, below))
            let top = letters(at: above.location), bottom = letters(at: below.location)
            assert(start, isAt: top, "start of \(one) to \(other)")
            assert(end, isAt: bottom, "end of \(one) to \(other)")
            XCTAssertGreaterThanOrEqual(highlight.count, 2)
            for rect in highlight {
                XCTAssertFalse(rect.minY < bottom.lowerBound - 0.5 && rect.maxY > top.upperBound + 0.5, "\(rect) is in the room between \(one) and \(other)")
            }
        }
    }

    func testAGapWithAViewIsLeftOutToo() {
        make("one\n\ntwo")
        let mark = UIView()
        editor.setGaps([MarkdownGap(after: 3, height: 40, view: mark)])
        editor.layoutIfNeeded()
        assert(selection(range("one")).end, isAt: letters(at: range("one").location), "one")
        let all = selection(NSRange(location: 0, length: view.text.utf16.count))
        for rect in all.highlight { XCTAssertFalse(rect.intersects(mark.frame.insetBy(dx: 0, dy: 1)), "\(rect)") }
    }

    // MARK: - Without words

    func testTheCaretInAnEmptyLineIsWhereItsFirstLetterWillBe() {
        for scale: CGFloat in [1, 1.7] {
            for page in ["", "one", "# one", "- one", "one\n\ntwo"] {
                make(page, scale: scale)
                view.selectedRange = NSRange(location: view.text.utf16.count, length: 0)
                if !page.isEmpty { view.insertText("\n") }
                editor.layoutIfNeeded()
                let empty = view.caretRect(for: view.selectedTextRange!.start)
                view.insertText("x")
                editor.layoutIfNeeded()
                let typed = view.selectedRange.location - 1
                assert(empty, isAt: letters(at: typed, scale: scale), "empty line after “\(page)” at \(scale)")
                assert(view.caretRect(for: view.selectedTextRange!.start), isAt: letters(at: typed, scale: scale), "x after “\(page)” at \(scale)")
            }
        }
    }

    // MARK: - Another theme

    /// Lines as high as their font, with room between them, before and after paragraphs.
    func testTheDefaultThemeToo() {
        make("# Title\n\nA paragraph that goes over a few lines of the page, so that it has a middle line and `code` too.\n\n> Quote\n\n- item", theme: .default, source: .canonical)
        let layout = view.layoutManager
        for word in ["Title", "paragraph", "middle", "code", "too.", "Quote", "item"] {
            let range = range(word), glyph = layout.glyphIndexForCharacter(at: range.location)
            let font = view.textStorage.attribute(.font, at: range.location, effectiveRange: nil) as! UIFont
            let baseline = view.textContainerInset.top + layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + layout.location(forGlyphAt: glyph).y
            let letters = (baseline - font.ascender)...(baseline - font.descender)
            assert(caret(range.location + 1), isAt: letters, "caret in \(word)")
            let selection = selection(range)
            for rect in selection.highlight + [selection.start, selection.end].compactMap({ $0 }) { assert(rect, isAt: letters, word) }
        }
    }
}
