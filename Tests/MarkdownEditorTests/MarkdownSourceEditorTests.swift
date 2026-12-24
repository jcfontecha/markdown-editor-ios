#if canImport(UIKit)
import UIKit
#endif
import XCTest
@testable import Lexical
import LexicalListPlugin
@testable import MarkdownEditor

/// The editor with `SourceFormatting.preserved`, through its text view as a keyboard uses it.
@MainActor
final class MarkdownSourceEditorTests: XCTestCase {
    private var window: UIWindow!
    private var editor: MarkdownEditorContentView!
    private var view: UITextView { editor.textView }

    static func configuration(_ features: MarkdownFeatureSet = .writing) -> MarkdownEditorConfiguration {
        MarkdownEditorConfiguration(
            features: features,
            behavior: EditorBehavior(autoSave: false, autoCorrection: true, smartQuotes: true, returnKeyBehavior: .insertParagraph, startWithTitle: false, sourceFormatting: .preserved),
            commandBar: CommandBarContent([]))
    }

    override func setUp() async throws { make() }
    override func tearDown() async throws { window.isHidden = true; window = nil; editor = nil }

    private func make(_ features: MarkdownFeatureSet = .writing) {
        editor = MarkdownEditorContentView(configuration: Self.configuration(features))
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        editor.frame = window.bounds
        window.addSubview(editor)
        window.isHidden = false
        view.becomeFirstResponder()
    }

    private var markdown: String { editor.exportMarkdown().value?.content ?? "nothing" }
    private var shown: String { view.text.replacingOccurrences(of: "\u{200B}", with: "") }

    private func load(_ markdown: String, caretAfter words: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotNil(editor.loadMarkdown(MarkdownDocument(content: markdown)).value, file: file, line: line)
        if let words { select(words, isCaret: true) }
    }

    private func select(_ words: String, isCaret: Bool = false) {
        let range = (view.text as NSString).range(of: words)
        XCTAssertNotEqual(range.location, NSNotFound, words)
        view.selectedRange = isCaret ? NSRange(location: range.upperBound, length: 0) : range
    }

    private func type(_ text: String) { for letter in text { view.insertText(String(letter)) } }

    /// The words before the caret in its line.
    private var caret: String {
        let text = view.text as NSString, line = text.lineRange(for: NSRange(location: view.selectedRange.location, length: 0))
        return text.substring(with: NSRange(location: line.location, length: view.selectedRange.location - line.location)).replacingOccurrences(of: "\u{200B}", with: "") + "|"
    }

    // MARK: - What is there stays

    func testEveryPageComesBackAsItWas() {
        for features in [MarkdownFeatureSet.writing, .standard] {
            make(features)
            for page in MarkdownSourceTests.documents + [Self.page] {
                load(page)
                XCTAssertEqual(markdown, page)
                // Being looked at changes nothing.
                for place in stride(from: 0, through: view.text.utf16.count, by: 7) { view.selectedRange = NSRange(location: place, length: 0) }
                XCTAssertEqual(markdown, page)
            }
        }
    }

    static let page = """
    # Making bread 🍞


    Things people get wrong:
    - too much flour
      - *weigh* it
    * not enough time
    1. mix
    3. fold
    - [ ] film the crust

    5 * 3 * 2 = 30, see [this](https://a.b/x_y_z) and `code *x*`
    > my grandmother said
    __init__ and @_some_name_

    **「重要」**です。*強調*も

    | a | b |
    """

    func testWordsTypedInOneLineChangeThatLineAlone() {
        for (words, now) in [("too much flour", "- too much flour!"), ("Making bread 🍞", "# Making bread 🍞!"), ("grandmother said", "> my grandmother said!"), ("3. fold", "3. fold!"), ("強調", "**「重要」**です。*強調!*も"), ("30", "5 * 3 * 2 = 30!, see [this](https://a.b/x_y_z) and `code *x*`")] {
            load(Self.page, caretAfter: words)
            type("!")
            let before = Self.page.components(separatedBy: "\n"), after = markdown.components(separatedBy: "\n")
            XCTAssertEqual(before.count, after.count)
            XCTAssertEqual(zip(before, after).filter { $0 != $1 }.map(\.1), [now])
            view.deleteBackward()
            XCTAssertEqual(markdown, Self.page, words)
        }
    }

    func testTypingAPage() {
        load("")
        type("# Title\nWords **that** are _here_.\n- one\n- two\n\nEnd")
        // The second dash is typed in a list item, where it is text.
        XCTAssertEqual(markdown, "# Title\n\nWords **that** are *here*.\n\n- one\n- - two\n\nEnd")
        load("")
        type("- one\ntwo\n\n## Next\n* a")
        XCTAssertEqual(markdown, "- one\n- two\n\n## Next\n\n* a")
        XCTAssertEqual(shown, "one\ntwo\nNext\na")
        XCTAssertEqual(editor.getCurrentBlockType(), .unorderedList)
    }

    func testMarksThatAreOffAreText() {
        load("")
        type("1. one\n> two\n`c` ~~s~~ [l](u)")
        XCTAssertEqual(markdown, "1. one\n\n> two\n\n`c` ~~s~~ [l](u)")
        XCTAssertEqual(shown, "1. one\n> two\n`c` ~~s~~ [l](u)")
    }

    func testReturnAndBackspaceAreEachOthersUndoing() {
        load(Self.page, caretAfter: "not enough")
        type("\n")
        XCTAssertEqual(caret, "|")
        XCTAssertTrue(markdown.contains("* not enough\n*  time\n"), markdown)
        view.deleteBackward()
        XCTAssertTrue(markdown.contains("* not enough\n\n time\n1. mix"), markdown)
        view.deleteBackward()
        XCTAssertEqual(caret, "not enough|")
        XCTAssertEqual(markdown, Self.page)
    }

    // MARK: - Looks

    func testButtons() {
        load("one two", caretAfter: "one")
        editor.setBlockType(.heading(level: .h1))
        XCTAssertEqual(markdown, "# one two")
        XCTAssertEqual(caret, "one|")
        XCTAssertEqual(editor.getCurrentBlockType(), .heading(level: .h1))
        editor.setBlockType(.heading(level: .h1))
        editor.setBlockType(.unorderedList)
        XCTAssertEqual(markdown, "- one two")
        editor.setBlockType(.unorderedList)
        XCTAssertEqual(markdown, "one two")
        select("two")
        editor.applyFormatting(.bold)
        XCTAssertEqual(markdown, "one **two**")
        XCTAssertEqual(view.selectedRange, NSRange(location: 4, length: 3))
        editor.applyFormatting(.italic)
        XCTAssertEqual(markdown, "one ***two***")
        XCTAssertEqual(editor.getCurrentFormatting(), [.bold, .italic])
        editor.applyFormatting(.bold)
        XCTAssertEqual(markdown, "one *two*")
    }

    func testBoldIsSwitchedOnBeforeTyping() {
        for page in ["", "a ", "- ", "# "] {
            load(page)
            editor.applyFormatting(.bold)
            XCTAssertEqual(editor.getCurrentFormatting(), .bold, page)
            type("b")
            editor.applyFormatting(.bold)
            type("c")
            XCTAssertEqual(markdown, page + "**b**c")
        }
    }

    func testBoldOverLines() {
        load("one two\n\n- three\n- four five\n\n\n\nsix")
        view.selectedRange = NSRange(location: 4, length: (view.text as NSString).range(of: "four").upperBound - 4)
        editor.applyFormatting(.bold)
        XCTAssertEqual(markdown, "one **two**\n\n- **three**\n- **four** five\n\n\n\nsix")
        editor.applyFormatting(.bold)
        XCTAssertEqual(markdown, "one two\n\n- three\n- four five\n\n\n\nsix")
    }

    func testTypingAfterMarksHasNoLook() {
        load("")
        type("a **b** c *d*, e")
        XCTAssertEqual(markdown, "a **b** c *d*, e")
        XCTAssertEqual(shown, "a b c d, e")
    }

    func testWhatIsntSwitchedOnIsRefused() {
        load("one")
        view.selectAll(nil)
        editor.applyFormatting(.code)
        editor.setBlockType(.quote)
        editor.setBlockType(.orderedList)
        XCTAssertEqual(markdown, "one")
    }

    // MARK: - Undo

    func testUndoOfAMarkGivesTheLettersBack() {
        load("x\n\n* y", caretAfter: "x")
        type(" **b**")
        XCTAssertEqual(shown, "x b\ny")
        editor.undo()
        XCTAssertEqual(shown, "x **b**\ny")
        editor.redo()
        XCTAssertEqual(shown, "x b\ny")
        editor.undo()
        editor.undo()
        XCTAssertEqual(markdown, "x\n\n* y")
    }

    func testEveryStepCanBeTakenBack() {
        load(Self.page, caretAfter: "my grand")
        var steps = [markdown]
        func step(_ what: () -> Void) { what(); if markdown != steps.last { steps.append(markdown) } }
        step { editor.setBlockType(.heading(level: .h2)) }
        step { select("bread"); editor.applyFormatting(.italic) }
        step { select("time"); view.insertText("a\nb") }
        step { view.selectedRange = NSRange(location: 3, length: 60); view.deleteBackward() }
        step { view.selectAll(nil); editor.setBlockType(.unorderedList) }
        XCTAssertEqual(steps.count, 6)
        for step in steps.dropLast().reversed() { editor.undo(); XCTAssertEqual(markdown, step) }
        for step in steps.dropFirst() { editor.redo(); XCTAssertEqual(markdown, step) }
    }

    // MARK: - The pasteboard

    /// The general one asks the person first.
    private let pasteboard = UIPasteboard.withUniqueName()
    private func send(_ command: CommandType) { _ = editor.editorForTesting.dispatchCommand(type: command, payload: pasteboard) }

    func testCopyAndPaste() {
        load("# One\n\n* **two** three\n* four")
        view.selectAll(nil)
        send(.copy)
        XCTAssertEqual(pasteboard.string, "One\n\n* two three\n* four")
        load("")
        send(.paste)
        XCTAssertEqual(markdown, "# One\n\n* **two** three\n* four")
        select("two three\nfo")
        send(.cut)
        XCTAssertEqual(markdown, "# One\n\n* ur")
        XCTAssertEqual(pasteboard.string, "* two three\n* fo")
        select("One", isCaret: true)
        send(.paste)
        XCTAssertEqual(markdown, "# One\n\n* **two** three\n* fo\n* ur")
        XCTAssertEqual(caret, "fo|")
    }

    func testPlainTextIsPastedAsItIs() {
        pasteboard.string = "5 * 3 * 2\r\nroses\nviolets\n\n\n#tag"
        load("a\n\nb", caretAfter: "a")
        send(.paste)
        XCTAssertEqual(markdown, "a5 * 3 * 2\nroses\nviolets\n\n\n#tag\n\nb")
        type(".")
        XCTAssertEqual(markdown, "a5 * 3 * 2\nroses\nviolets\n\n\n#tag.\n\nb")
    }

    // MARK: - Input methods

    func testComposing() {
        load("**a** b\n\n- c", caretAfter: "a")
        for text in ["k", "か", "かん", "漢"] { view.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0)) }
        XCTAssertFalse(editor.updateMarkdown("other"))
        XCTAssertNotNil(view.markedTextRange)
        XCTAssertEqual(view.text, "a漢 b\nc")
        view.unmarkText()
        XCTAssertEqual(shown, "a漢 b\nc")
        XCTAssertTrue(["**a漢** b\n\n- c", "**a**漢 b\n\n- c"].contains(markdown), markdown)
        type("字")
        XCTAssertEqual(shown, "a漢字 b\nc")
    }

    func testComposingInAnEmptyLine() {
        for page in ["", "# ", "- ", "a\n\n"] {
            load(page)
            for text in ["n", "に", "にほん", "日本"] { view.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0)) }
            view.unmarkText()
            XCTAssertEqual(markdown, page + "日本")
            type("。\n語")
            XCTAssertTrue(markdown.hasPrefix(page + "日本。\n"), markdown)
            XCTAssertEqual(shown.suffix(5), "日本。\n語")
        }
    }

    func testReplacingAWordAsTheKeyboardDoes() throws {
        load("- the **qick** fox")
        let start = try XCTUnwrap(view.position(from: view.beginningOfDocument, offset: 4)), end = try XCTUnwrap(view.position(from: start, offset: 4))
        view.replace(try XCTUnwrap(view.textRange(from: start, to: end)), withText: "quick")
        XCTAssertEqual(shown, "the quick fox")
        XCTAssertEqual(markdown, "- the **quick** fox")
    }

    // MARK: - Changes from outside

    func testUpdatingKeepsTheCaretAndTheRest() {
        load("# One\n\ntwo __x__ three\n\n* four\n* five", caretAfter: "two __x__ th")
        let nodes = keys()
        XCTAssertTrue(editor.updateMarkdown("# One\n\nNew.\n\ntwo __x__ and three\n\n* four\n* 4.5\n* five"))
        XCTAssertEqual(markdown, "# One\n\nNew.\n\ntwo __x__ and three\n\n* four\n* 4.5\n* five")
        XCTAssertEqual(caret, "two __x__ and th|")
        XCTAssertEqual(nodes.subtracting(keys()), [], "the lines that were there still are")
        type("!")
        XCTAssertEqual(markdown, "# One\n\nNew.\n\ntwo __x__ and th!ree\n\n* four\n* 4.5\n* five")
    }

    private func keys() -> Set<String> {
        var keys: Set<String> = []
        try? editor.editorForTesting.read { keys = Set((getRoot()?.getChildren() ?? []).flatMap { [$0.key] + (($0 as? ListNode)?.getChildrenKeys() ?? []) }) }
        return keys
    }

    func testAnyUpdateGivesThatPage() {
        var random = Seeded(state: 3)
        let lines = ["one two", "# Title", "- a", "- b", "* **c**", "", "2 * 3 * 4", "_x_ y", "日本語", "## *h*", "[ ] z"]
        func page() -> [String] { (0..<Int.random(in: 1...9, using: &random)).map { _ in lines.randomElement(using: &random)! } }
        var now = page()
        load(now.joined(separator: "\n"))
        for round in 0..<300 {
            if round % 3 == 0 { now = page() } else { now[Int.random(in: 0..<now.count, using: &random)] = lines.randomElement(using: &random)! }
            let text = now.joined(separator: round % 2 == 0 ? "\n" : "\n\n")
            let length = view.text.utf16.count, start = Int.random(in: 0...length, using: &random)
            view.selectedRange = NSRange(location: start, length: Bool.random(using: &random) ? 0 : Int.random(in: 0...(length - start), using: &random))
            XCTAssertTrue(editor.updateMarkdown(text))
            XCTAssertEqual(markdown, text)
            XCTAssertEqual(shown, MarkdownSource(text, syntax: MarkdownSyntax(.writing)).rows.map(\.text).joined(separator: "\n"))
            if round % 5 == 0 { XCTAssertEqual(look(of: view), look(ofNew: text), text) }
        }
    }

    /// How the text of a view looks: what is changed in place has to look as if it were loaded.
    private func look(of view: UITextView) -> NSAttributedString {
        let look = NSMutableAttributedString(string: view.text)
        view.storage.enumerateAttributes(in: NSRange(location: 0, length: view.storage.length)) { attributes, range, _ in
            look.addAttributes(attributes.filter { [.font, .paragraphStyle, .foregroundColor, .kern].contains($0.key) }, range: range)
        }
        return look
    }

    private func look(ofNew markdown: String) -> NSAttributedString {
        let other = MarkdownEditorContentView(configuration: Self.configuration())
        other.frame = editor.frame
        _ = other.loadMarkdown(MarkdownDocument(content: markdown))
        return look(of: other.textView)
    }

    /// Words come in one after the other, as from a model that is writing.
    func testWordsComingIn() {
        let whole = "# One\n\nSome *more* words of **it all**.\n\n- a list\n- with two\n\nEnd."
        load("")
        for end in whole.indices { XCTAssertTrue(editor.updateMarkdown(String(whole[...end]))); XCTAssertEqual(markdown, String(whole[...end])) }
        XCTAssertEqual(shown, "One\nSome more words of it all.\na list\nwith two\nEnd.")
    }

    /// Words that come later, while the person goes on writing.
    func testAnUpdateThatCanBeTakenBack() {
        load("one\n\ntwo", caretAfter: "two")
        type(" and")
        XCTAssertTrue(editor.updateMarkdown("one\n\n**New** words.\n\nMore of them.\n\ntwo and", isUndoable: true))
        XCTAssertEqual(caret, "two and|")
        type(" three")
        XCTAssertEqual(markdown, "one\n\n**New** words.\n\nMore of them.\n\ntwo and three")

        editor.undo()
        XCTAssertEqual(markdown, "one\n\n**New** words.\n\nMore of them.\n\ntwo and", "what was typed after it is a step of its own")
        editor.undo()
        XCTAssertEqual(markdown, "one\n\ntwo and", "all of the words go at once, and only they")
        editor.undo()
        XCTAssertEqual(markdown, "one\n\ntwo", "what was typed before is still to be taken back")
        for step in ["one\n\ntwo and", "one\n\n**New** words.\n\nMore of them.\n\ntwo and", "one\n\n**New** words.\n\nMore of them.\n\ntwo and three"] {
            editor.redo()
            XCTAssertEqual(markdown, step)
        }
    }

    func testAnUpdateInTheMiddleOfALineCanBeTakenBack() {
        load("- the fox\n- a *dog*", caretAfter: "the ")
        XCTAssertTrue(editor.updateMarkdown("- the quick\n\nbrown fox\n- a *dog*", isUndoable: true))
        XCTAssertEqual(markdown, "- the quick\n\nbrown fox\n- a *dog*")
        editor.undo()
        XCTAssertEqual(markdown, "- the fox\n- a *dog*")
        XCTAssertEqual(look(of: view), look(ofNew: markdown))
        type("!")
        XCTAssertEqual(markdown.filter { $0 == "!" }.count, 1)
    }

    func testAnUpdateOnAnEmptyPageCanBeTakenBack() {
        load("")
        XCTAssertTrue(editor.updateMarkdown("Words.", isUndoable: true))
        editor.undo()
        XCTAssertEqual(markdown, "")
        type("a")
        XCTAssertEqual(markdown, "a")
    }

    func testAnUpdateThatChangesNothingIsNoStep() {
        load("one", caretAfter: "one")
        type("!")
        XCTAssertTrue(editor.updateMarkdown("one!", isUndoable: true))
        editor.undo()
        XCTAssertEqual(markdown, "one")
    }

    func testAnUpdateWaitsForLettersThatArePutTogether() {
        load("a", caretAfter: "a")
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        XCTAssertFalse(editor.updateMarkdown("other", isUndoable: true))
        view.unmarkText()
        XCTAssertEqual(markdown, "aか")
        XCTAssertTrue(editor.updateMarkdown("aか\n\nother", isUndoable: true))
        editor.undo()
        XCTAssertEqual(markdown, "aか")
    }

    func testAnUpdateThatCantBeTakenBackStartsAnew() {
        load("one", caretAfter: "one")
        type("!")
        XCTAssertTrue(editor.updateMarkdown("one! two", isUndoable: true))
        XCTAssertTrue(editor.updateMarkdown("three"))
        editor.undo()
        XCTAssertEqual(markdown, "three")
    }

    // MARK: - Places and marks

    func testPlaces() {
        let page = "# One\n\na **b *c*** d\n- 👍 e\n\n\n\nf"
        load(page)
        func texts(_ words: String) -> [String] { editor.textRanges(ofMarkdown: [(page as NSString).range(of: words)])[0].map { (view.text as NSString).substring(with: $0) } }
        XCTAssertEqual(texts("# One\n\na"), ["One", "a"])
        XCTAssertEqual(texts("b *c*** d"), ["b c d"])
        XCTAssertEqual(texts("**"), [])
        XCTAssertEqual(texts("👍 e\n\n\n\nf"), ["👍 e", "f"])
        XCTAssertEqual(texts(page), ["One", "a b c d", "👍 e", "f"])
    }

    func testMarksAreDrawnAndNotInTheText() {
        load("one **two** three")
        func color(at place: Int) -> UIColor? { view.storage.attribute(.foregroundColor, at: place, effectiveRange: nil) as? UIColor }
        let before = NSAttributedString(attributedString: view.textStorage)
        editor.setMarks([MarkdownMark(range: NSRange(location: 6, length: 3), textColor: .red, background: .green)])
        XCTAssertEqual(before, view.textStorage)
        let marks = editor.renderingAttributesForTesting
        XCTAssertEqual(marks.map(\.range), [NSRange(location: 4, length: 3)])
        XCTAssertEqual(marks.first?.attributes[.foregroundColor] as? UIColor, .red)
        XCTAssertNotNil(UIGraphicsImageRenderer(bounds: view.bounds).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }.cgImage)
        type("x")
        XCTAssertEqual(editor.renderingAttributesForTesting.count, 0)
    }

    // MARK: - What the app is told

    func testTheDelegateHearsOfTheSelection() async throws {
        final class Listener: MarkdownEditorDelegate {
            var (selections, changes) = (0, 0)
            func markdownEditorDidChangeSelection(_ editor: any MarkdownEditorInterface) { selections += 1 }
            func markdownEditorDidChange(_ editor: any MarkdownEditorInterface) { changes += 1 }
            func markdownEditor(_ editor: any MarkdownEditorInterface, menuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? { UIMenu(title: "\(range)") }
        }
        let listener = Listener()
        load("# one two\n\n**three**")
        editor.delegate = listener
        func turn() async { await withCheckedContinuation { next in DispatchQueue.main.async { DispatchQueue.main.async { next.resume() } } } }
        for _ in 0..<3 { await turn() }
        (listener.selections, listener.changes) = (0, 0)
        select("two")
        await turn()
        XCTAssertEqual(listener.selections, 1)
        listener.changes = 0
        XCTAssertEqual(editor.getCurrentBlockType(), .heading(level: .h1))
        XCTAssertEqual(editor.selectedText, "two")
        select("three")
        XCTAssertEqual(editor.getCurrentFormatting(), .bold)
        await turn()
        XCTAssertEqual(listener.selections, 2)
        type("x")
        await turn()
        XCTAssertEqual(listener.selections, 3)
        XCTAssertGreaterThan(listener.changes, 0)
        XCTAssertEqual(markdown, "# one two\n\n**x**")
        let range = try XCTUnwrap(view.textRange(from: view.beginningOfDocument, to: view.endOfDocument))
        XCTAssertEqual(view.editMenu(for: range, suggestedActions: [])?.title, "{0, 9}")
    }

    func testTheSystemsUndo() throws {
        load("one")
        let undo = try XCTUnwrap(view.undoManager)
        XCTAssertFalse(undo.canUndo)
        editor.setBlockType(.unorderedList)
        select("one", isCaret: true)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(markdown, "one")
        undo.redo()
        XCTAssertEqual(markdown, "- one")
        select("n", isCaret: true)
        type("x")
        undo.undo()
        XCTAssertEqual(markdown, "- one")
        type("y")
        XCTAssertEqual(markdown, "- onye", "the caret is where the change was")
    }

    func testScrollingItself() {
        let words = (0..<80).map { "line \($0)" }.joined(separator: "\n\n")
        load(words)
        editor.isScrollEnabled = true
        editor.layoutIfNeeded()
        XCTAssertEqual(view.bounds.height, 800)
        XCTAssertGreaterThan(view.contentSize.height, 1_500)
        view.scrollRangeToVisible(NSRange(location: view.text.utf16.count, length: 0))
        editor.layoutIfNeeded()
        let height = view.contentSize.height
        open(after: "line 79")
        XCTAssertEqual(view.contentSize.height, height + 40, accuracy: 1, "a gap at the end can be scrolled to")
        XCTAssertEqual(editor.intrinsicContentSize.height, UIView.noIntrinsicMetric)
    }

    // MARK: - Gaps

    private let mark = UIView()

    /// Keeps a gap open after the line with these words.
    private func open(after words: String, height: CGFloat = 40) {
        let place = (markdown as NSString).range(of: words).upperBound
        editor.setGaps([MarkdownGap(after: place, height: height, view: mark)])
        editor.layoutIfNeeded()
    }

    /// The first words of the lines above and below the gap, or nil when it is closed.
    private var around: [String]? {
        editor.layoutIfNeeded()
        guard mark.superview != nil, !mark.isHidden else { return nil }
        let layout = editor.lexicalView.layoutManager, text = view.text as NSString, inset = view.room.top
        var (above, below) = ("", "")
        layout.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs)) { rect, _, _, glyphs, stop in
            let words = text.substring(with: layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
                .replacingOccurrences(of: "\u{200B}", with: "").trimmingCharacters(in: .newlines)
            if rect.maxY + inset <= self.mark.frame.maxY + 0.5 { above = words } else {
                XCTAssertGreaterThanOrEqual(rect.minY + inset, self.mark.frame.maxY - 0.5, "nothing is under the gap")
                below = words
                stop.pointee = true
            }
        }
        return [above, below]
    }

    func testAGapIsNeverInTheText() {
        let page = "one\n\n**two** words\n\n- three"
        load(page, caretAfter: "one")
        type("!")
        let (text, undo) = (view.text, editor.undoStack.count)
        let caret = view.caretRect(for: view.selectedTextRange!.start)
        open(after: "words")
        XCTAssertEqual(around, ["two words", "three"])
        XCTAssertEqual(view.text, text)
        XCTAssertEqual(markdown, "one!\n\n**two** words\n\n- three")
        XCTAssertEqual(editor.undoStack.count, undo)
        XCTAssertEqual(view.caretRect(for: view.selectedTextRange!.start), caret)
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        view.selectedRange = NSRange(location: 0, length: view.text.utf16.count)
        editor.lexicalView.editor.dispatchCommand(type: .copy, payload: pasteboard)
        XCTAssertEqual(pasteboard.string, "one!\n\ntwo words\n\n- three")

        editor.undo()
        XCTAssertEqual(markdown, page)
        XCTAssertEqual(around, ["two words", "three"])
        editor.setGaps([])
        editor.layoutIfNeeded()
        XCTAssertNil(around)
    }

    func testAGapStandsAfterTheParagraphOfItsPlace() {
        let page = "# One\n\n\ntwo\nthree\n- four\n- five"
        load(page)
        let places = ["# O": "One", "# One": "One", "# One\n\n": "One", "# One\n\n\n": "two", "# One\n\n\ntwo": "two", "# One\n\n\ntwo\n": "three",
                      "# One\n\n\ntwo\nthree\n- four": "four", page: "five", page + page: "five"]
        for (before, above) in places {
            editor.setGaps([MarkdownGap(after: before.utf16.count, height: 40, view: mark)])
            XCTAssertEqual(around?.first, above, before)
        }
        load("")
        editor.setGaps([MarkdownGap(after: 0, height: 40, view: mark)])
        XCTAssertEqual(around, ["", ""])
    }

    func testAGapStaysWithItsParagraph() {
        load("one\n\ntwo\n\nthree", caretAfter: "one")
        open(after: "two")
        type("\nnew\n- item\n\n")
        XCTAssertEqual(around, ["two", "three"])
        select("two", isCaret: true)
        type(" and more")
        XCTAssertEqual(around, ["two and more", "three"])
        type("\nafter")
        XCTAssertEqual(around, ["two and more", "after"])
        for _ in 0..<6 { view.deleteBackward() }
        XCTAssertEqual(around, ["two and more", "three"])
        select("three")
        view.selectedRange.length = 0
        view.deleteBackward()
        XCTAssertEqual(around, ["two and morethree", ""])
        type(String(repeating: " many words", count: 12))
        XCTAssertEqual(around?.last, "")
        XCTAssertTrue(shown.hasSuffix(around?.first?.trimmingCharacters(in: .whitespaces) ?? "none"))
    }

    func testAGapStaysWhenItsParagraphBecomesAnotherKindOfBlock() {
        load("one\n\ntwo\n\nthree")
        open(after: "two")
        select("two")
        view.selectedRange.length = 0
        type("- ")
        XCTAssertEqual(markdown, "one\n\n- two\n\nthree")
        XCTAssertEqual(around, ["two", "three"])
        editor.undo()
        XCTAssertEqual(around, ["- two", "three"], "the letters as they were typed")
        editor.redo()
        XCTAssertEqual(around, ["two", "three"])
        XCTAssertTrue(editor.updateMarkdown("one\n\n## two\n\nthree"))
        XCTAssertEqual(around, ["two", "three"])
        view.selectedRange = NSRange(location: 0, length: view.text.utf16.count)
        XCTAssertTrue(editor.setBlockTypeInSource(.unorderedList))
        XCTAssertEqual(markdown.components(separatedBy: "- ").count, 4)
        XCTAssertEqual(around, ["two", "three"])
    }

    func testAGapIsClosedWhileItsParagraphIsDeleted() {
        load("one\n\ntwo\n\nthree")
        open(after: "two")
        let range = (view.text as NSString).range(of: "two\n")
        view.selectedRange = range
        view.deleteBackward()
        XCTAssertEqual(shown, "one\nthree")
        let isThere = around != nil
        editor.undo()
        XCTAssertEqual(shown, "one\ntwo\nthree")
        XCTAssertEqual(around, ["two", "three"])
        XCTAssertTrue(editor.updateMarkdown("one\n\nthree"))
        XCTAssertNil(around)
        XCTAssertFalse(isThere)
    }

    /// Words that were on their way take the place of the gap, as one step back.
    func testWordsArriveWhereTheGapWas() {
        load("one\n\ntwo\n\nthree", caretAfter: "three")
        type("!")
        open(after: "two")
        XCTAssertTrue(editor.updateMarkdown("one\n\ntwo\n\nspoken words\n\nthree!", isUndoable: true))
        XCTAssertEqual(around, ["two", "spoken words"])
        editor.setGaps([])
        XCTAssertNil(around)
        XCTAssertEqual(caret, "three!|")
        editor.undo()
        XCTAssertEqual(markdown, "one\n\ntwo\n\nthree!")
        XCTAssertNil(around)
    }

    func testAnEditorAsHighAsItsTextGrowsWithAGap() {
        editor.isScrollEnabled = false
        load((0..<8).map { "line \($0)" }.joined(separator: "\n\n"))
        let height = editor.intrinsicContentSize.height
        for words in ["line 3", "line 7"] {
            open(after: words)
            XCTAssertEqual(editor.intrinsicContentSize.height, height + 40, accuracy: 1, words)
        }
        editor.setGaps([])
        XCTAssertEqual(editor.intrinsicContentSize.height, height, accuracy: 1)
    }

    // MARK: - Size

    /// Prints how long things take on a page of 3,500 words. How long is too long depends on the machine.
    func testALongPage() {
        let page = (0..<120).map { "Paragraph \($0) has some words in it, **bold** ones and *others*, and goes on for a while, so that it is as long as people write them.\n\n- item \($0)\n- another" }.joined(separator: "\n\n")
        let start = CACurrentMediaTime()
        load(page, caretAfter: "Paragraph 60")
        print("Long page, ms: load", (CACurrentMediaTime() - start) * 1000)
        func median(_ name: String, _ what: () -> Void) {
            let times = (0..<9).map { _ in let start = CACurrentMediaTime(); what(); return (CACurrentMediaTime() - start) * 1000 }.sorted()
            print("Long page, ms:", name, times[4])
        }
        median("letter") { view.insertText("x") }
        median("return") { view.insertText("\n") }
        median("backspace") { view.deleteBackward() }
        median("update") { XCTAssertTrue(editor.updateMarkdown(markdown + "!")) }
        median("export") { _ = markdown }
        median("marks") { editor.setMarks([MarkdownMark(range: NSRange(location: 5_000, length: 300), textColor: .red)]) }
        open(after: "Paragraph 60")
        median("letter with a gap") { view.insertText("x") }
    }
}
