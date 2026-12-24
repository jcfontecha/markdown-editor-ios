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
    func setNeedsLayout() { needsLayout = true }
    func layoutIfNeeded() { layoutSubtreeIfNeeded() }
}

struct TestTextPosition: Equatable { let offset: Int }
struct TestTextRange: Equatable { let start: TestTextPosition, end: TestTextPosition }

struct TestSelectionRect { var rect: CGRect, containsStart = false, containsEnd = false }

extension TextView {
    /// The ends are the ones of the highlight, which has no handles on the Mac.
    func selectionRects(for range: TestTextRange) -> [TestSelectionRect] {
        let rects = highlight(of: NSRange(location: range.start.offset, length: range.end.offset - range.start.offset))
        guard var start = rects.first, var end = rects.last else { return [] }
        let last = end.maxX
        (start.size.width, end.size.width, end.origin.x) = (0, 0, last)
        return [TestSelectionRect(rect: start, containsStart: true)] + rects.map { TestSelectionRect(rect: $0) } + [TestSelectionRect(rect: end, containsEnd: true)]
    }

    var beginningOfDocument: TestTextPosition { .init(offset: 0) }

    func position(from start: TestTextPosition, offset: Int) -> TestTextPosition? {
        (0...storage.length).contains(start.offset + offset) ? .init(offset: start.offset + offset) : nil
    }

    func textRange(from start: TestTextPosition, to end: TestTextPosition) -> TestTextRange? { .init(start: start, end: end) }

    func offset(from start: TestTextPosition, to end: TestTextPosition) -> Int { end.offset - start.offset }

    var selectedTextRange: TestTextRange? {
        .init(start: .init(offset: selectedRange.location), end: .init(offset: selectedRange.upperBound))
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

#endif
