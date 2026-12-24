/*
 * MarkdownEditorEvents
 *
 * What the text view tells the editor, and the undo gestures and keys of the system.
 */

import Lexical
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Passes on what happens in the text view.
final class MarkdownTextViewEvents: NSObject, LexicalViewDelegate {
    weak var editor: MarkdownEditorContentView?

    func textViewDidBeginEditing(textView: LexicalView) {
        guard let editor else { return }
        #if !canImport(UIKit)
        editor.updateEditingState(true)
        #endif
        editor.delegate?.markdownEditorDidBeginEditing(editor)
    }

    func textViewDidEndEditing(textView: LexicalView) {
        guard let editor else { return }
        #if !canImport(UIKit)
        editor.updateEditingState(false)
        #endif
        editor.delegate?.markdownEditorDidEndEditing(editor)
    }

    func textViewShouldChangeText(_ textView: LexicalView, range: NSRange, replacementText text: String) -> Bool { true }

    #if canImport(UIKit)
    @available(iOS, deprecated: 17.0)
    func textView(_ textView: LexicalView, shouldInteractWith URL: URL, in selection: RangeSelection?, interaction: UITextItemInteraction) -> Bool { false }
    #else
    func textView(_ textView: LexicalView, shouldInteractWith URL: URL, in selection: RangeSelection?) -> Bool { false }
    #endif

    func textView(_ textView: LexicalView, editMenuForTextIn range: NSRange, suggestedActions: [PlatformMenuElement]) -> PlatformMenu? {
        guard let editor else { return nil }
        return editor.delegate?.markdownEditor(editor, menuForTextIn: range, suggestedActions: suggestedActions)
    }
}

/// Shaking, swiping with three fingers, ⌘Z and the Edit menu take back what the editor's own undo does.
final class MarkdownEditorUndoManager: UndoManager {
    weak var editor: MarkdownEditorContentView?

    override var canUndo: Bool { editor.map { !$0.undoStack.isEmpty } ?? false }
    override var canRedo: Bool { editor.map { !$0.redoStack.isEmpty } ?? false }
    override func undo() { editor?.undo() }
    override func redo() { editor?.redo() }
}

extension MarkdownEditorContentView {
    /// The selected words, as they show.
    public var selectedText: String {
        (textView.storage.string as NSString).substring(with: textView.selectedRange).replacingOccurrences(of: emptyTextCaretAnchor, with: "")
    }

    /// Tells the delegate once, however often the selection changes until then.
    func scheduleSelectionChange() {
        guard !isSelectionChangePending, delegate != nil else { return }
        isSelectionChangePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isSelectionChangePending = false
            delegate?.markdownEditorDidChangeSelection(self)
        }
    }

    /// Puts the caret where an undo or redo changed something.
    func placeCaret(changedFrom before: String) {
        let old = before.utf16, new = textView.storage.string.utf16
        let start = zip(old, new).prefix { $0 == $1 }.count
        let end = zip(old.dropFirst(start).reversed(), new.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        textView.selectedRange = NSRange(location: new.count - end, length: 0)
        syncUIKitTypingAttributesFromCaret()
        updatePlaceholder()
        lexicalView.showPlaceholderText()
    }
}
