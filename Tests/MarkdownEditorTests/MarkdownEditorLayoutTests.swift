import XCTest
import Lexical
@testable import MarkdownEditor

@MainActor
final class MarkdownEditorLayoutTests: MarkdownTestCase {
    private enum TestFailure: Error {
        case editor(MarkdownEditorError)
    }

    private func sizeEditor() {
        markdownEditor.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        markdownEditor.layoutIfNeeded()
    }

    private func id(_ value: String) -> MarkdownBlockID {
        MarkdownBlockID(rawValue: value)
    }

    private func load(_ blocks: [MarkdownBlock]) throws {
        sizeEditor()
        switch markdownEditor.loadBlocks(MarkdownBlockDocument(blocks: blocks)) {
        case .success:
            settleLayout()
        case .failure(let error):
            throw TestFailure.editor(error)
        }
    }

    private func settleLayout() {
        markdownEditor.setNeedsLayout()
        markdownEditor.layoutIfNeeded()
        markdownEditor.textView.layoutManager.ensureLayout(
            for: markdownEditor.textView.textContainer
        )
        markdownEditor.blockLayout.refreshForTesting()
    }

    private func setMinimumHeight(
        _ minimumHeight: CGFloat?,
        for blockID: MarkdownBlockID
    ) throws {
        if case .failure(let error) = markdownEditor.blockLayout.setMinimumHeight(
            minimumHeight,
            for: blockID
        ) {
            throw TestFailure.editor(error)
        }
    }

    private func textNodes(in node: Node) -> [TextNode] {
        if let text = node as? TextNode {
            return [text]
        }
        guard let element = node as? ElementNode else { return [] }
        return element.getChildren().flatMap(textNodes(in:))
    }

    private func select(
        blockIndex: Int,
        offset: Int
    ) throws {
        try editor.update {
            guard let block = getRoot()?.getChildAtIndex(index: blockIndex),
                  let text = textNodes(in: block).first else {
                throw LexicalError.invariantViolation("Missing selection target")
            }
            let point = Point(
                key: text.key,
                offset: min(offset, text.getTextContentSize()),
                type: .text
            )
            try setSelection(
                RangeSelection(anchor: point, focus: point, format: TextFormat())
            )
        }
    }

    private func assertHealthyRows(
        expectedIDs: [MarkdownBlockID],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let rows = markdownEditor.blockLayout.blocks
        XCTAssertEqual(rows.map(\.id), expectedIDs, file: file, line: line)
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, file: file, line: line)
        XCTAssertTrue(
            rows.allSatisfy { $0.rect.height > 0 },
            "Every structural block must retain measurable geometry",
            file: file,
            line: line
        )
        for (current, next) in zip(rows, rows.dropFirst()) {
            XCTAssertLessThanOrEqual(
                current.rect.maxY,
                next.rect.minY + 0.001,
                "Companion rows must not overlap",
                file: file,
                line: line
            )
        }
    }

    private func exportedBlockIDs() throws -> [MarkdownBlockID] {
        switch markdownEditor.exportBlocks() {
        case .success(let document):
            return document.blocks.map(\.id)
        case .failure(let error):
            throw TestFailure.editor(error)
        }
    }

    func testRowsJoinOrderedBlockIDsToContiguousGeometry() throws {
        try load([
            MarkdownBlock(id: id("heading"), blockType: .heading(level: .h2), markdown: "## Heading"),
            MarkdownBlock(id: id("paragraph"), blockType: .paragraph, markdown: "A paragraph that wraps when the editor is narrow enough to need another line."),
            MarkdownBlock(id: id("list"), blockType: .unorderedList, markdown: "- One\n- Two"),
            MarkdownBlock(id: id("quote"), blockType: .quote, markdown: "> A quote"),
            MarkdownBlock(id: id("code"), blockType: .codeBlock, markdown: "```\nlet one = 1\nlet two = 2\n```")
        ])

        let rows = markdownEditor.blockLayout.blocks
        XCTAssertEqual(rows.map(\.id), ["heading", "paragraph", "list", "quote", "code"].map(id))
        XCTAssertEqual(rows.map(\.blockType), [
            .heading(level: .h2), .paragraph, .unorderedList, .quote, .codeBlock
        ])
        XCTAssertTrue(rows.allSatisfy { $0.rect.height > 0 })

        for (current, next) in zip(rows, rows.dropFirst()) {
            XCTAssertEqual(current.rect.maxY, next.rect.minY, accuracy: 0.001)
            XCTAssertLessThanOrEqual(current.textRange.location, next.textRange.location)
        }
    }

    func testWidthChangeRemeasuresWrappedRowsWithoutChangingIdentity() throws {
        try load([
            MarkdownBlock(
                id: id("wrapped"),
                blockType: .paragraph,
                markdown: String(repeating: "Width-sensitive text ", count: 12)
            ),
            MarkdownBlock(id: id("tail"), blockType: .paragraph, markdown: "Tail")
        ])
        let wideRows = markdownEditor.blockLayout.blocks

        markdownEditor.frame.size.width = 220
        settleLayout()
        let narrowRows = markdownEditor.blockLayout.blocks

        XCTAssertEqual(narrowRows.map(\.id), wideRows.map(\.id))
        XCTAssertGreaterThan(narrowRows[0].rect.height, wideRows[0].rect.height)
        XCTAssertEqual(narrowRows[0].rect.maxY, narrowRows[1].rect.minY, accuracy: 0.001)
        assertHealthyRows(expectedIDs: wideRows.map(\.id))
    }

    func testMeasurePadRemeasureConvergesWithoutOscillation() throws {
        try load([
            MarkdownBlock(id: id("row"), blockType: .paragraph, markdown: "Short")
        ])
        let initialHeight = try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height)
        let requestedHeight = initialHeight + 80

        if case .failure(let error) = markdownEditor.blockLayout.setMinimumHeight(
            initialHeight - 10,
            for: id("row")
        ) {
            throw TestFailure.editor(error)
        }
        settleLayout()
        XCTAssertEqual(
            try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height),
            initialHeight,
            accuracy: 0.001
        )

        var settledHeights: [CGFloat] = []
        for _ in 0..<5 {
            if case .failure(let error) = markdownEditor.blockLayout.setMinimumHeight(
                requestedHeight,
                for: id("row")
            ) {
                throw TestFailure.editor(error)
            }
            settleLayout()
            settledHeights.append(try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height))
        }

        XCTAssertEqual(settledHeights[0], requestedHeight, accuracy: 1)
        for height in settledHeights.dropFirst() {
            XCTAssertEqual(height, settledHeights[0], accuracy: 0.001)
        }

        if case .failure(let error) = markdownEditor.blockLayout.setMinimumHeight(
            initialHeight + 30,
            for: id("row")
        ) {
            throw TestFailure.editor(error)
        }
        settleLayout()
        XCTAssertEqual(
            try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height),
            initialHeight + 30,
            accuracy: 1
        )

        if case .failure(let error) = markdownEditor.blockLayout.setMinimumHeight(nil, for: id("row")) {
            throw TestFailure.editor(error)
        }
        settleLayout()
        XCTAssertEqual(
            try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height),
            initialHeight,
            accuracy: 1
        )
    }

    func testTerminalCompoundBlocksGrowToRequestedMinimumHeight() throws {
        let cases: [(
            name: String,
            blocks: [MarkdownBlock],
            targetID: MarkdownBlockID
        )] = [
            (
                "empty paragraph",
                [
                    MarkdownBlock(
                        id: id("before-empty"),
                        blockType: .paragraph,
                        markdown: "Before"
                    ),
                    MarkdownBlock(id: id("empty"), blockType: .paragraph, markdown: "")
                ],
                id("empty")
            ),
            (
                "multi-item list",
                [
                    MarkdownBlock(
                        id: id("list"),
                        blockType: .unorderedList,
                        markdown: "- One\n- Two\n- Three"
                    )
                ],
                id("list")
            ),
            (
                "code block with blank lines",
                [
                    MarkdownBlock(
                        id: id("code"),
                        blockType: .codeBlock,
                        markdown: "```\nfirst\n\nthird\n```"
                    )
                ],
                id("code")
            ),
            (
                "multi-paragraph quote",
                [
                    MarkdownBlock(
                        id: id("quote"),
                        blockType: .quote,
                        markdown: "> First paragraph\n> Second paragraph"
                    )
                ],
                id("quote")
            )
        ]

        for testCase in cases {
            try load(testCase.blocks)
            let initialHeight = try XCTUnwrap(
                markdownEditor.blockLayout.blocks.first(where: {
                    $0.id == testCase.targetID
                })?.rect.height,
                testCase.name
            )
            let requestedHeight = initialHeight + 48

            try setMinimumHeight(requestedHeight, for: testCase.targetID)
            settleLayout()

            XCTAssertEqual(
                try XCTUnwrap(
                    markdownEditor.blockLayout.blocks.first(where: {
                        $0.id == testCase.targetID
                    })?.rect.height
                ),
                requestedHeight,
                accuracy: 1,
                "\(testCase.name) must grow by the requested 48 points"
            )
        }
    }

    func testTwoMinimumHeightSettersBeforeLayoutConvergeToLatestHeight() throws {
        try load([
            MarkdownBlock(id: id("row"), blockType: .paragraph, markdown: "Short")
        ])
        let initialHeight = try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height)

        try setMinimumHeight(initialHeight + 60, for: id("row"))
        try setMinimumHeight(initialHeight + 80, for: id("row"))
        settleLayout()

        XCTAssertEqual(
            try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height),
            initialHeight + 80,
            accuracy: 1
        )
    }

    func testTextAndMinimumHeightChangesBeforeLayoutUseCurrentNaturalHeight() throws {
        try load([
            MarkdownBlock(id: id("row"), blockType: .paragraph, markdown: "Short")
        ])
        try select(blockIndex: 0, offset: 5)

        editor.dispatchCommand(
            type: .insertText,
            payload: String(repeating: " expanding content", count: 30)
        )
        try setMinimumHeight(420, for: id("row"))
        settleLayout()

        XCTAssertEqual(
            try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height),
            420,
            accuracy: 1
        )
    }

    func testWrapAndMinimumHeightChangesInSameTurnUseRewrappedNaturalHeight() throws {
        try load([
            MarkdownBlock(
                id: id("row"),
                blockType: .paragraph,
                markdown: String(repeating: "Width-sensitive content ", count: 12)
            )
        ])

        markdownEditor.frame.size.width = 220
        try setMinimumHeight(360, for: id("row"))
        settleLayout()

        XCTAssertEqual(
            try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height),
            360,
            accuracy: 1
        )
    }

    func testMinimumHeightIsNotAnUndoStep() throws {
        try load([
            MarkdownBlock(id: id("row"), blockType: .paragraph, markdown: "Short")
        ])
        let initialHeight = try XCTUnwrap(markdownEditor.blockLayout.blocks.first?.rect.height)
        try select(blockIndex: 0, offset: 5)
        markdownEditor.textView.insertText("x")
        settleLayout()

        try setMinimumHeight(initialHeight + 60, for: id("row"))
        settleLayout()

        markdownEditor.undo()
        settleLayout()
        XCTAssertEqual(markdownEditor.exportMarkdown().value?.content, "Short", "undo reverts the typing, not the padding")

        markdownEditor.redo()
        settleLayout()
        XCTAssertEqual(markdownEditor.exportMarkdown().value?.content, "Shortx", "padding does not clear redo")
    }

    func testRowsTrackSplitMergeConversionUndoAndRedo() throws {
        try load([
            MarkdownBlock(id: id("original"), blockType: .paragraph, markdown: "Alpha"),
            MarkdownBlock(id: id("tail"), blockType: .paragraph, markdown: "Tail")
        ])
        assertHealthyRows(expectedIDs: [id("original"), id("tail")])

        try select(blockIndex: 0, offset: 2)
        editor.dispatchCommand(type: .insertParagraph)
        settleLayout()
        let splitIDs = try exportedBlockIDs()
        XCTAssertEqual(splitIDs.count, 3)
        assertHealthyRows(expectedIDs: splitIDs)

        markdownEditor.undo()
        settleLayout()
        assertHealthyRows(expectedIDs: [id("original"), id("tail")])

        markdownEditor.redo()
        settleLayout()
        XCTAssertEqual(try exportedBlockIDs(), splitIDs)
        assertHealthyRows(expectedIDs: splitIDs)

        try select(blockIndex: 1, offset: 0)
        editor.dispatchCommand(type: .deleteCharacter, payload: true)
        settleLayout()
        let mergedIDs = try exportedBlockIDs()
        XCTAssertEqual(mergedIDs.count, 2)
        assertHealthyRows(expectedIDs: mergedIDs)

        try select(blockIndex: 0, offset: 1)
        markdownEditor.setBlockType(.quote)
        settleLayout()
        let convertedIDs = try exportedBlockIDs()
        XCTAssertEqual(convertedIDs, mergedIDs)
        XCTAssertEqual(
            markdownEditor.blockLayout.blocks.first?.blockType,
            .quote
        )
        assertHealthyRows(expectedIDs: convertedIDs)
    }

    func testRowsTrackMultiBlockPasteWithoutStaleGeometry() throws {
        try load([
            MarkdownBlock(id: id("before"), blockType: .paragraph, markdown: "Before"),
            MarkdownBlock(id: id("target"), blockType: .paragraph, markdown: "")
        ])
        try select(blockIndex: 1, offset: 0)
        let pasteboard = try XCTUnwrap(
            UIPasteboard(
                name: UIPasteboard.Name("MarkdownEditorLayoutTests"),
                create: true
            )
        )
        pasteboard.string = "Pasted one\n\nPasted two"
        XCTAssertTrue(editor.dispatchCommand(type: .paste, payload: pasteboard))
        settleLayout()

        let pastedIDs = try exportedBlockIDs()
        XCTAssertEqual(pastedIDs.count, 3)
        XCTAssertEqual(pastedIDs.first, id("before"))
        XCTAssertFalse(pastedIDs.contains(id("target")))
        assertHealthyRows(expectedIDs: pastedIDs)
    }

    func testConsecutiveEmptyParagraphsHaveDistinctNonoverlappingRows() throws {
        let expectedIDs = ["before", "empty-one", "empty-two", "after"].map(id)
        try load([
            MarkdownBlock(id: expectedIDs[0], blockType: .paragraph, markdown: "Before"),
            MarkdownBlock(id: expectedIDs[1], blockType: .paragraph, markdown: ""),
            MarkdownBlock(id: expectedIDs[2], blockType: .paragraph, markdown: ""),
            MarkdownBlock(id: expectedIDs[3], blockType: .paragraph, markdown: "After")
        ])

        assertHealthyRows(expectedIDs: expectedIDs)
    }

    func testLayoutPassesDoNotDecodeBlockStatePerRow() throws {
        try load((0..<40).map {
            MarkdownBlock(
                id: id("row-\($0)"),
                blockType: .paragraph,
                markdown: "Row \($0)"
            )
        })
        XCTAssertEqual(markdownEditor.blockLayout.blocks.count, 40)

        let traversalCount = markdownEditor.blockStructureTraversalCountForTesting
        for _ in 0..<20 {
            markdownEditor.blockLayout.refreshForTesting()
        }

        XCTAssertEqual(
            markdownEditor.blockStructureTraversalCountForTesting,
            traversalCount,
            "Layout refreshes must reuse the structure cache instead of traversing and decoding each block ID."
        )
    }

    func testPlainMarkdownReloadRemovesStaleRowsAndMintsNewIDs() throws {
        try load([
            MarkdownBlock(id: id("old-a"), blockType: .paragraph, markdown: "A"),
            MarkdownBlock(id: id("old-b"), blockType: .paragraph, markdown: "B")
        ])

        switch markdownEditor.loadMarkdown(MarkdownDocument(content: "Replacement")) {
        case .success:
            settleLayout()
        case .failure(let error):
            throw TestFailure.editor(error)
        }

        let rows = markdownEditor.blockLayout.blocks
        XCTAssertEqual(rows.count, 1)
        XCTAssertFalse(rows.map(\.id).contains(id("old-a")))
        XCTAssertFalse(rows.map(\.id).contains(id("old-b")))
    }
}
