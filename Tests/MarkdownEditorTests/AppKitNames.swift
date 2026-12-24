#if !canImport(UIKit)
import AppKit
@testable import Lexical

@testable import MarkdownEditor

// The tests were written for UIKit and say what the editor does on every platform. These are UIKit's names for the same things on
// the Mac, so that each test is there once.

typealias UIFont = NSFont
typealias UIColor = NSColor
typealias UIView = NSView
typealias UILabel = NSTextField
typealias UITextView = TextView
typealias UIPasteboard = NSPasteboard
typealias UIMenu = NSMenu
typealias UIMenuElement = NSMenuItem
typealias UIEdgeInsets = NSEdgeInsets

/// The content of a window that never comes on screen.
final class UIWindow: NSView {
    private let window_: NSWindow

    override init(frame: NSRect) {
        window_ = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window_.isReleasedWhenClosed = false
        super.init(frame: frame)
        window_.contentView = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
}

extension NSView {
    func focus() { window?.makeFirstResponder(self) }
    func setNeedsLayout() { needsLayout = true }
    func layoutIfNeeded() { layoutSubtreeIfNeeded() }
}

struct TestTextPosition: Equatable { let offset: Int }
struct TestTextRange: Equatable { let start: TestTextPosition, end: TestTextPosition }

struct TestSelectionRect { var rect: CGRect, containsStart = false, containsEnd = false }

extension TextView {
    /// The Mac has no handles. The ends are where the carets are, and the last one is as high as the last letter selected.
    func selectionRects(for range: TestTextRange) -> [TestSelectionRect] {
        let rects = highlight(of: NSRange(location: range.start.offset, length: range.end.offset - range.start.offset))
        func end(_ caret: CGRect) -> CGRect { CGRect(x: caret.minX, y: caret.minY, width: 0, height: caret.height) }
        var last = end(caretRect(at: range.end.offset, affinity: .upstream))
        if range.end.offset > range.start.offset, let letters = layouter.letterHeight(at: range.end.offset - 1) {
            last.origin.y = room.top + letters.lowerBound
            last.size.height = letters.upperBound - letters.lowerBound
        }
        return [TestSelectionRect(rect: end(caretRect(at: range.start.offset)), containsStart: true)] + rects.map { TestSelectionRect(rect: $0) }
            + [TestSelectionRect(rect: last, containsEnd: true)]
    }

    /// AppKit's `font` is the first letter's.
    var typingFont: NSFont? { typingAttributes[.font] as? NSFont }

    var beginningOfDocument: TestTextPosition { .init(offset: 0) }

    /// The text view is as high as what it scrolls.
    var contentSize: CGSize { frame.size }

    var endOfDocument: TestTextPosition { .init(offset: storage.length) }

    /// The menu is over what is selected.
    func editMenu(for range: TestTextRange, suggestedActions: [NSMenuItem]) -> NSMenu? {
        selectedRange = NSRange(location: range.start.offset, length: range.end.offset - range.start.offset)
        let menu = NSMenu()
        menu.items = suggestedActions
        return editMenu(suggesting: menu)
    }

    func position(from start: TestTextPosition, offset: Int) -> TestTextPosition? {
        (0...storage.length).contains(start.offset + offset) ? .init(offset: start.offset + offset) : nil
    }

    func textRange(from start: TestTextPosition, to end: TestTextPosition) -> TestTextRange? { .init(start: start, end: end) }

    func offset(from start: TestTextPosition, to end: TestTextPosition) -> Int { end.offset - start.offset }

    var selectedTextRange: TestTextRange? {
        .init(start: .init(offset: selectedRange.location), end: .init(offset: selectedRange.upperBound))
    }

    /// As the spell checker changes a word: it asks first.
    func replace(_ range: TestTextRange, withText text: String) {
        if shouldChangeText(in: NSRange(location: range.start.offset, length: range.end.offset - range.start.offset), replacementString: text) {
            fatalError("Lexical makes the change itself")
        }
    }

    func caretRect(for position: TestTextPosition) -> CGRect { caretRect(at: position.offset) }

    var attributedText: NSAttributedString? { NSAttributedString(attributedString: storage) }
}

extension NSPasteboard {
    var string: String? {
        get { string(forType: .string) }
        set {
            clearContents()
            if let newValue { setString(newValue, forType: .string) }
        }
    }

    convenience init?(name: Name, create: Bool) { self.init(name: name) }

    static func remove(withName name: Name) { NSPasteboard(name: name).releaseGlobally() }
}

extension NSTextField {
    var text: String? { stringValue }
}

#else
import Lexical
import UIKit

extension UIView {
    func focus() { becomeFirstResponder() }
}

extension UITextView {
    var typingFont: UIFont? { font }
}
#endif

extension UITextView {
    /// The text view is in a scroll view on the Mac.
    var lexicalView: LexicalView {
        var view = superview
        while let parent = view, !(parent is LexicalView) { view = parent.superview }
        return view as! LexicalView
    }
}
