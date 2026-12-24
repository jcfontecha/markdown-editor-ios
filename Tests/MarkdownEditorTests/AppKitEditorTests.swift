#if !canImport(UIKit)
import AppKit
import XCTest
@testable import MarkdownEditor

/// The keys, menus and input methods of the Mac, and the Markdown that comes of them.
@MainActor
final class AppKitEditorTests: XCTestCase {
    private let nowhere = NSRange(location: NSNotFound, length: 0)
    private var editor: MarkdownEditorContentView!
    private var window: NSWindow!
    private var view: PlatformTextView { editor.textView }

    override func setUp() async throws {
        editor = MarkdownEditorContentView(configuration: .init(
            features: .writing,
            behavior: .init(autoSave: false, autoCorrection: false, smartQuotes: false, returnKeyBehavior: .smart, startWithTitle: false, sourceFormatting: .preserved),
            commandBar: .init([])))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = editor
        editor.layoutSubtreeIfNeeded()
        window.makeFirstResponder(view)
    }

    override func tearDown() async throws {
        window.close()
        (window, editor) = (nil, nil)
    }

    private var markdown: String {
        guard case .success(let document) = editor.exportMarkdown() else { return "nothing exported" }
        return document.content
    }

    private func load(_ markdown: String, caretAfter words: String? = nil) {
        _ = editor.loadMarkdown(MarkdownDocument(content: markdown))
        if let words { view.setSelectedRange(NSRange(location: range(words).upperBound, length: 0)) }
    }

    private func range(_ words: String) -> NSRange { (view.string as NSString).range(of: words) }

    /// Return is a command to a text view, the rest is text.
    private func type(_ text: String) {
        for character in text {
            if character == "\n" { view.doCommand(by: #selector(NSResponder.insertNewline)) } else { view.insertText(String(character), replacementRange: nowhere) }
        }
    }

    private func press(_ command: Selector, times: Int = 1) {
        for _ in 0..<times { view.doCommand(by: command) }
    }

    private func menuItem(_ action: String) -> NSMenuItem { NSMenuItem(title: action, action: Selector((action)), keyEquivalent: "") }

    // MARK: - Typing

    func testTypingMarkdown() {
        type("# Title\nSome text\n- one\ntwo\n\nAfter")
        XCTAssertEqual(markdown, "# Title\n\nSome text\n\n- one\n- two\n\nAfter")
        XCTAssertEqual(editor.getCurrentBlockType(), .paragraph)
    }

    func testBackspaceTakesTheBlockTypeFirst() {
        load("# Head\n\nBody")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        press(#selector(NSResponder.deleteBackward))
        XCTAssertEqual(markdown, "Head\n\nBody")

        load("Before\n\n- item", caretAfter: "Before\n")
        press(#selector(NSResponder.deleteBackward))
        XCTAssertEqual(markdown, "Before\n\nitem")
    }

    func testDeletingByWordAndLine() {
        load("One two\n\nThree four", caretAfter: "four")
        press(#selector(NSResponder.deleteWordBackward))
        XCTAssertEqual(markdown, "One two\n\nThree ")
        press(#selector(NSResponder.deleteToBeginningOfLine))
        XCTAssertEqual(view.string.replacingOccurrences(of: "\u{200B}", with: ""), "One two\n")
        type("New")
        XCTAssertEqual(markdown, "One two\n\nNew")
    }

    // MARK: - Bold and italics

    func testBoldAndItalic() {
        load("Hello", caretAfter: "Hello")
        type(" ")
        editor.applyFormatting(.bold)
        type("bold")
        XCTAssertEqual(editor.getCurrentFormatting(), .bold)
        editor.applyFormatting(.bold)
        type(" end")
        view.setSelectedRange(range("end"))
        editor.applyFormatting(.italic)
        XCTAssertEqual(markdown, "Hello **bold** *end*")

        let written = markdown
        load(written)
        XCTAssertEqual(markdown, written)
        view.setSelectedRange(range("bold"))
        editor.applyFormatting(.bold)
        XCTAssertEqual(markdown, "Hello bold *end*")
    }

    // MARK: - Undo

    func testUndoAndRedoOfTheEditMenu() {
        let undo = menuItem("undo:"), redo = menuItem("redo:")
        XCTAssertFalse(view.validateUserInterfaceItem(undo))
        type("# Title\nWords")
        let written = markdown
        XCTAssertTrue(view.validateUserInterfaceItem(undo))
        XCTAssertFalse(view.validateUserInterfaceItem(redo))
        while view.validateUserInterfaceItem(undo) { XCTAssertTrue(view.tryToPerform(undo.action!, with: nil)) }
        XCTAssertEqual(markdown, "")
        while view.validateUserInterfaceItem(redo) { XCTAssertTrue(view.tryToPerform(redo.action!, with: nil)) }
        XCTAssertEqual(markdown, written)
        editor.isEditable = false
        XCTAssertFalse(view.validateUserInterfaceItem(undo))
        XCTAssertFalse(view.validateUserInterfaceItem(menuItem("paste:")))
    }

    // MARK: - Input methods

    func testMarkedTextInABoldWord() {
        load("Some **bold** words", caretAfter: "bold")
        for text in ["に", "にほん", "日本"] {
            view.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0), replacementRange: nowhere)
        }
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertFalse(editor.updateMarkdown("Other"), "not while letters are put together")
        view.insertText("日本", replacementRange: nowhere)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(markdown, "Some **bold日本** words")
    }

    // MARK: - Pasteboard

    func testCopyAndPaste() {
        load("One **two** three\n\n- four")
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        view.setSelectedRange(range("two"))
        XCTAssertTrue(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
        XCTAssertEqual(pasteboard.string(forType: .string), "two")
        view.setSelectedRange(NSRange(location: range("four").upperBound, length: 0))
        XCTAssertTrue(view.readSelection(from: pasteboard, type: .string))
        XCTAssertEqual(markdown, "One **two** three\n\n- four**two**")

        load("Before", caretAfter: "Before")
        pasteboard.clearContents()
        pasteboard.setString("\n## Head\n\n- item", forType: .string)
        XCTAssertTrue(view.readSelection(from: pasteboard, type: .string))
        XCTAssertEqual(markdown, "Before\n\n## Head\n\n- item")
    }

    // MARK: - Marks and gaps

    func testMarksAreDrawn() throws {
        load("Some words with a color")
        editor.layoutSubtreeIfNeeded()
        func colors() throws -> (red: Int, blue: Int) {
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            var count = (red: 0, blue: 0)
            for x in 0..<bitmap.pixelsWide {
                for y in 0..<min(bitmap.pixelsHigh, 120) {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.9 else { continue }
                    if color.redComponent > 0.8, color.blueComponent < 0.4 { count.red += 1 }
                    if color.blueComponent > 0.8, color.redComponent < 0.4 { count.blue += 1 }
                }
            }
            return count
        }
        let plain = try colors()
        XCTAssertEqual(plain.red + plain.blue, 0)
        editor.setMarks([
            MarkdownMark(range: (markdown as NSString).range(of: "words"), textColor: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)),
            MarkdownMark(range: (markdown as NSString).range(of: "color"), background: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),
        ])
        let marked = try colors()
        XCTAssertGreaterThan(marked.red, 20)
        XCTAssertGreaterThan(marked.blue, 200)
        editor.setMarks([])
        XCTAssertEqual(try colors().red, 0)
    }

    func testAGapHoldsAViewThatIsClicked() {
        // More than the least height of an editor.
        let page = "One\n\nTwo\n\nThree\n\nFour\n\nFive\n\nSix"
        load(page)
        let button = NSButton(title: "Gap", target: nil, action: nil)
        editor.layoutSubtreeIfNeeded()
        let height = editor.intrinsicContentSize.height
        editor.setGaps([MarkdownGap(after: 1, height: 50, view: button)])
        editor.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.intrinsicContentSize.height, height + 50, accuracy: 1)
        XCTAssertEqual(button.frame.height, 50)
        let middle = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: editor.superview)
        XCTAssertTrue(editor.hitTest(middle)?.isDescendant(of: button) ?? false)
        XCTAssertTrue(view.accessibilityChildren()?.contains { ($0 as AnyObject) === button || ($0 as AnyObject) === button.cell } ?? false)
        XCTAssertEqual(markdown, page)
    }
}
#endif
