import Lexical

#if canImport(UIKit)
#if canImport(UIKit)
import UIKit
#endif
#else
import AppKit
#endif

@testable import MarkdownEditor

extension PlatformTextView {
    /// A selection set from code is told to UITextView's delegate by hand. On the Mac there is one way to set it, which tells.
    func tellSelectionChanged() {
        #if canImport(UIKit)
        delegate?.textViewDidChangeSelection?(self)
        #endif
    }

    // AppKit has these as optionals.

    var layouter: NSLayoutManager {
        let layoutManager: NSLayoutManager? = layoutManager
        return layoutManager!
    }

    var container: NSTextContainer {
        let textContainer: NSTextContainer? = textContainer
        return textContainer!
    }

    /// What is drawn.
    var picture: CGImage? {
        #if canImport(UIKit)
        UIGraphicsImageRenderer(bounds: bounds).image { _ in drawHierarchy(in: bounds, afterScreenUpdates: true) }.cgImage
        #else
        guard let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: bitmap)
        return bitmap.cgImage
        #endif
    }
}
