import XCTest
import Lexical
@testable import MarkdownEditor

@MainActor
final class StreamingReplacementTests: MarkdownTestCase {

    func testStartReplacement_usesContextToSelectBestBlock() throws {
        try editor.update {
            guard let root = getActiveEditorState()?.getRootNode() else {
                XCTFail("No root node available")
                return
            }

            try root.getChildren().forEach { child in
                try child.remove()
            }

            let p1 = ParagraphNode()
            try p1.append([TextNode(text: "hello world")])

            let p2 = ParagraphNode()
            try p2.append([TextNode(text: "hi world again")])

            try root.append([p1, p2])
        }

        let session = try markdownEditor.startReplacement(
            findText: "world",
            beforeContext: "hi ",
            afterContext: " again"
        )

        session.setText("REPLACED")
        session.finish()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(exported.contains("hello world"), "First paragraph should remain unchanged")
        XCTAssertTrue(exported.contains("hi REPLACED again"), "Second paragraph should contain the replacement")
        XCTAssertFalse(exported.contains("hi world again"), "Original second paragraph text should be gone")
    }

    func testCancelReplacement_restoresOriginalText() throws {
        try editor.update {
            guard let root = getActiveEditorState()?.getRootNode() else {
                XCTFail("No root node available")
                return
            }

            try root.getChildren().forEach { child in
                try child.remove()
            }

            let p = ParagraphNode()
            try p.append([TextNode(text: "original text")])
            try root.append([p])
        }

        let session = try markdownEditor.startReplacement(
            findText: "original",
            beforeContext: nil,
            afterContext: nil
        )

        session.append("new")
        session.cancel()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(exported.contains("original text"))
        XCTAssertFalse(exported.contains("new"))
    }

    func testDroppedReplacementSessionCancelsAndRestoresOriginalText() async throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "original text"))
        let before = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)

        var session: ReplacementSession? = try markdownEditor.startReplacement(
            findText: "original",
            beforeContext: nil,
            afterContext: nil
        )
        XCTAssertFalse(markdownEditor.textView.isEditable)

        session?.append("new")
        session = nil

        await waitForSessionDeinitCleanup()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertEqual(exported, before)
        XCTAssertTrue(markdownEditor.textView.isEditable)
    }

    func testFinishedReplacementSessionCanBeDroppedWithoutCancelingFinishedContent() async throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "original text"))

        var session: ReplacementSession? = try markdownEditor.startReplacement(
            findText: "original",
            beforeContext: nil,
            afterContext: nil
        )
        XCTAssertFalse(markdownEditor.textView.isEditable)

        session?.append("kept")
        session?.finish()
        XCTAssertEqual(session?.isActive, false)
        XCTAssertTrue(markdownEditor.textView.isEditable)

        let finished = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(finished.contains("kept text"))
        XCTAssertFalse(finished.contains("original text"))

        session = nil

        await waitForSessionDeinitCleanup()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertEqual(exported, finished)
        XCTAssertTrue(markdownEditor.textView.isEditable)
    }

    func testStartReplacement_throwsWhenSessionAlreadyActive() throws {
        try editor.update {
            guard let root = getActiveEditorState()?.getRootNode() else {
                XCTFail("No root node available")
                return
            }

            try root.getChildren().forEach { child in
                try child.remove()
            }

            let p = ParagraphNode()
            try p.append([TextNode(text: "hello world")])
            try root.append([p])
        }

        let s1 = try markdownEditor.startReplacement(findText: "world", beforeContext: nil, afterContext: nil)

        XCTAssertThrowsError(
            try markdownEditor.startReplacement(findText: "hello", beforeContext: nil, afterContext: nil)
        ) { error in
            XCTAssertEqual(error as? StreamingReplacementError, .sessionAlreadyActive)
        }

        s1.cancel()
    }

    func testLoadingADocumentEndsTheActiveSession() throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "Alpha doc"))
        let session = try markdownEditor.startReplacement(findText: "Alpha", beforeContext: nil, afterContext: nil)
        session.setText("Zeta")

        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "Beta doc"))
        XCTAssertTrue(markdownEditor.textView.isEditable, "the loaded document is editable again")

        session.cancel()
        XCTAssertEqual(markdownEditor.exportMarkdown().value?.content, "Beta doc")
        XCTAssertNoThrow(try markdownEditor.startReplacement(findText: "Beta", beforeContext: nil, afterContext: nil).cancel())
    }

    func testProgressiveMultilineReplacementKeepsSurroundingText() throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "abc"))
        let session = try markdownEditor.startReplacement(findText: "b", beforeContext: nil, afterContext: nil)
        session.setText("x\ny")
        session.setText("x\nyz")
        session.setText("x\nyz\nw")
        session.finish()

        XCTAssertEqual(rootTextContent(), "ax\nyz\nwc")
    }

    func testReplacementKeepsBlankAndEdgeNewlines() throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "abc"))
        let session = try markdownEditor.startReplacement(findText: "b", beforeContext: nil, afterContext: nil)
        session.setText("x\n\ny")
        session.setText("\nx\n\ny\n")
        session.finish()

        XCTAssertEqual(rootTextContent(), "a\nx\n\ny\nc")
    }

    func testMatchAfterCombiningCharacterReplacesTheMatchedText() throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "e\u{301}x"))
        let session = try markdownEditor.startReplacement(findText: "x", beforeContext: nil, afterContext: nil)
        session.setText("y")
        session.finish()

        XCTAssertEqual(rootTextContent(), "e\u{301}y")
    }

    private func rootTextContent() -> String {
        var text = ""
        try? editor.read { text = getRoot()?.getTextContent() ?? "" }
        return text
    }

    private func waitForSessionDeinitCleanup() async {
        let cleanup = expectation(description: "session deinit cleanup")
        Task { @MainActor in
            await Task.yield()
            cleanup.fulfill()
        }
        await fulfillment(of: [cleanup], timeout: 1.0)
    }
}
