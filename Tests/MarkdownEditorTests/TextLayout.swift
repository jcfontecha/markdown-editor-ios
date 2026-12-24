import Lexical

#if canImport(UIKit)
#if canImport(UIKit)
import UIKit
#endif
#else
import AppKit
#endif

@testable import MarkdownEditor

/// AppKit has these as optionals.
extension PlatformTextView {
    var layouter: NSLayoutManager {
        let layoutManager: NSLayoutManager? = layoutManager
        return layoutManager!
    }

    var container: NSTextContainer {
        let textContainer: NSTextContainer? = textContainer
        return textContainer!
    }
}
