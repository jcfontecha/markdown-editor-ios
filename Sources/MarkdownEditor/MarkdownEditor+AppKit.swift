/*
 * MarkdownEditor+AppKit
 *
 * The editor's views on the Mac. The text view scrolls itself, or is as high as its text in a scroll view of the host's.
 */

#if !canImport(UIKit)
import AppKit
import Lexical

extension MarkdownEditorContentView {
    /// The text scrolls in here while `isScrollEnabled` is on. Its `contentInsets` keep room for what lies over the text.
    public var scrollView: NSScrollView { lexicalView.scrollView }

    public override var isFlipped: Bool { true }

    public override var intrinsicContentSize: NSSize { contentSizeThatFits }

    public override func layout() {
        super.layout()
        followContentSize()
    }
}

extension MarkdownEditorView {
    /// What the text scrolls in. Its `contentInsets` keep room for what lies over the text.
    public var scrollView: NSScrollView { contentView.scrollView }

    public override var isFlipped: Bool { true }

    func setupScrollView() {
        contentView.isScrollEnabled = true
        contentView.autoresizingMask = [.width, .height]
        contentView.frame = bounds
        addSubview(contentView)
    }
}
#endif
