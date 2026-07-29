import SwiftUI
import XCTest
import MarkdownEditor

@MainActor
final class MarkdownEditorPublicLayoutAPITests: XCTestCase {
    func testLayoutFacadeIsAvailableWithoutImportingLexical() {
        let layout = MarkdownEditorLayout()
        let contentView = MarkdownEditorContentView()
        let scrollingView = MarkdownEditorView()
        let swiftUIView = MarkdownEditor(
            text: .constant(""),
            blockLayout: layout
        )

        _ = contentView.blockLayout
        _ = scrollingView.blockLayout
        _ = swiftUIView
    }
}
