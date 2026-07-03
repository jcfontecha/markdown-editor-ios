import XCTest
import Lexical
@testable import MarkdownEditor

@MainActor
final class StreamingAppendTests: MarkdownTestCase {

    func testAppendSession_appendsMarkdownAndIsSingleUndoStep() throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "Hello"))

        let session = try markdownEditor.startAppend()
        session.setText("## Appended\n\nMore text.")
        session.finish()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(exported.contains("Hello"))
        XCTAssertTrue(exported.contains("## Appended"))
        XCTAssertTrue(exported.contains("More text."))

        markdownEditor.undo()
        let afterUndo = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(afterUndo.contains("Hello"))
        XCTAssertFalse(afterUndo.contains("## Appended"))
        XCTAssertFalse(afterUndo.contains("More text."))

        markdownEditor.redo()
        let afterRedo = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(afterRedo.contains("## Appended"))
        XCTAssertTrue(afterRedo.contains("More text."))
    }

    func testAppendSession_cancelRestoresOriginal() throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "Hello"))

        let session = try markdownEditor.startAppend()
        session.setText("New paragraph")
        session.cancel()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(exported.contains("Hello"))
        XCTAssertFalse(exported.contains("New paragraph"))
    }

    func testDroppedAppendSessionCancelsAndRestoresOriginalText() async throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "Hello"))
        let before = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)

        var session: AppendSession? = try markdownEditor.startAppend()
        XCTAssertFalse(markdownEditor.textView.isEditable)

        session?.setText("New paragraph")
        session = nil

        await waitForSessionDeinitCleanup()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertEqual(exported, before)
        XCTAssertTrue(markdownEditor.textView.isEditable)
    }

    func testFinishedAppendSessionCanBeDroppedWithoutCancelingFinishedContent() async throws {
        _ = markdownEditor.loadMarkdown(MarkdownDocument(content: "Hello"))

        var session: AppendSession? = try markdownEditor.startAppend()
        XCTAssertFalse(markdownEditor.textView.isEditable)

        session?.setText("New paragraph")
        session?.finish()
        XCTAssertEqual(session?.isActive, false)
        XCTAssertTrue(markdownEditor.textView.isEditable)

        let finished = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertTrue(finished.contains("Hello"))
        XCTAssertTrue(finished.contains("New paragraph"))

        session = nil

        await waitForSessionDeinitCleanup()

        let exported = try XCTUnwrap(markdownEditor.exportMarkdown().value?.content)
        XCTAssertEqual(exported, finished)
        XCTAssertTrue(markdownEditor.textView.isEditable)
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
