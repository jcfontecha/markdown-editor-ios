/*
 * Platform
 *
 * What UIKit and AppKit call by different names. Lexical has the names both share: `PlatformColor`, `PlatformFont`, `PlatformView`.
 */

import Lexical

#if canImport(UIKit)
import UIKit

public typealias PlatformTextView = UITextView

extension PlatformTextView {
    var storage: NSTextStorage { textStorage }

    /// Around the text.
    var room: UIEdgeInsets {
        get { textContainerInset }
        set { textContainerInset = newValue }
    }
}

extension UIEdgeInsets {
    var isZero: Bool { self == .zero }
}

extension PlatformPasteboard {
    var text: String? { string }

    func contents(as type: String) -> Data? { data(forPasteboardType: type) }

    func set(_ text: String, and data: Data, as type: String) {
        items = [["public.utf8-plain-text": text, type: data]]
    }
}

extension UIFontDescriptor.SymbolicTraits {
    static let platformBold = traitBold, platformItalic = traitItalic
}

extension PlatformView {
    var pixelLength: CGFloat { 1 / max(traitCollection.displayScale, 1) }

    func identify(as name: String) { accessibilityIdentifier = name }
}
#else
import AppKit

public typealias PlatformTextView = TextView

extension PlatformTextView {
    var storage: NSTextStorage { textStorage ?? NSTextStorage() }

    /// Around the text.
    var room: NSEdgeInsets {
        get { textContainerInsets }
        set { textContainerInsets = newValue }
    }
}

extension NSEdgeInsets {
    var isZero: Bool { NSEdgeInsetsEqual(self, NSEdgeInsets()) }
}

extension PlatformPasteboard {
    var text: String? { string(forType: .string) }

    func contents(as type: String) -> Data? { data(forType: .init(type)) }

    func set(_ text: String, and data: Data, as type: String) {
        clearContents()
        setString(text, forType: .string)
        setData(data, forType: .init(type))
    }
}

extension NSFontDescriptor.SymbolicTraits {
    static let platformBold = bold, platformItalic = italic
}

extension PlatformView {
    var pixelLength: CGFloat { 1 / max(window?.backingScaleFactor ?? 2, 1) }

    func identify(as name: String) { setAccessibilityIdentifier(name) }

    func setNeedsLayout() { needsLayout = true }
    func layoutIfNeeded() { layoutSubtreeIfNeeded() }
}
#endif
