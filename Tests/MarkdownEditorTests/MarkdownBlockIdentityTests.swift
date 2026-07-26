import XCTest
import Lexical
import LexicalListPlugin
@testable import MarkdownEditor

@MainActor
final class MarkdownBlockIdentityTests: MarkdownTestCase {
    private enum TestFailure: Error {
        case editorError(MarkdownEditorError)
        case injectedLoadFailure
    }

    private func id(_ value: String) -> MarkdownBlockID {
        MarkdownBlockID(rawValue: value)
    }

    private func block(
        _ id: String,
        _ type: MarkdownBlockType = .paragraph,
        _ markdown: String
    ) -> MarkdownBlock {
        MarkdownBlock(id: self.id(id), blockType: type, markdown: markdown)
    }

    @discardableResult
    private func load(_ blocks: [MarkdownBlock]) throws -> MarkdownBlockDocument {
        let document = MarkdownBlockDocument(blocks: blocks)
        switch markdownEditor.loadBlocks(document) {
        case .success:
            return document
        case .failure(let error):
            throw TestFailure.editorError(error)
        }
    }

    private func exported() throws -> MarkdownBlockDocument {
        switch markdownEditor.exportBlocks() {
        case .success(let document):
            return document
        case .failure(let error):
            throw TestFailure.editorError(error)
        }
    }

    private func exportedIDs() throws -> [MarkdownBlockID] {
        try exported().blocks.map(\.id)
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
        itemIndex: Int? = nil,
        offset: Int
    ) throws {
        try editor.update {
            guard let root = getRoot(),
                  let block = root.getChildAtIndex(index: blockIndex) else {
                throw LexicalError.invariantViolation("Missing test block")
            }
            let selectionRoot: Node
            if let itemIndex,
               let list = block as? ListNode,
               let item = list.getChildAtIndex(index: itemIndex) {
                selectionRoot = item
            } else {
                selectionRoot = block
            }
            guard let text = textNodes(in: selectionRoot).first else {
                throw LexicalError.invariantViolation("Missing test text node")
            }
            let point = Point(
                key: text.key,
                offset: min(offset, text.getTextContentSize()),
                type: .text
            )
            try setSelection(RangeSelection(anchor: point, focus: point, format: TextFormat()))
        }
    }

    private func selectRange(
        startBlock: Int,
        startItem: Int? = nil,
        startOffset: Int,
        endBlock: Int,
        endItem: Int? = nil,
        endOffset: Int
    ) throws {
        try editor.update {
            guard let root = getRoot(),
                  let startRoot = root.getChildAtIndex(index: startBlock),
                  let endRoot = root.getChildAtIndex(index: endBlock) else {
                throw LexicalError.invariantViolation("Missing test range blocks")
            }

            func selectedNode(_ root: Node, item: Int?) -> Node? {
                guard let item else { return root }
                return (root as? ListNode)?.getChildAtIndex(index: item)
            }

            guard let startNode = selectedNode(startRoot, item: startItem),
                  let endNode = selectedNode(endRoot, item: endItem),
                  let startText = textNodes(in: startNode).first,
                  let endText = textNodes(in: endNode).last else {
                throw LexicalError.invariantViolation("Missing test range text")
            }
            let anchor = Point(
                key: startText.key,
                offset: min(startOffset, startText.getTextContentSize()),
                type: .text
            )
            let focus = Point(
                key: endText.key,
                offset: min(endOffset, endText.getTextContentSize()),
                type: .text
            )
            try setSelection(RangeSelection(anchor: anchor, focus: focus, format: TextFormat()))
        }
    }

    private func makeListItemEmpty(blockIndex: Int, itemIndex: Int) throws {
        try editor.update {
            guard let list = getRoot()?.getChildAtIndex(index: blockIndex) as? ListNode,
                  let item = list.getChildAtIndex(index: itemIndex) as? ListItemNode else {
                throw LexicalError.invariantViolation("Missing list item")
            }
            for child in item.getChildren() {
                try child.remove()
            }
            let anchor = createTextNode(text: emptyTextCaretAnchor)
            try item.append([anchor])
            let point = Point(key: anchor.key, offset: 0, type: .text)
            try setSelection(RangeSelection(anchor: point, focus: point, format: TextFormat()))
        }
    }

    private func pressEnter() {
        editor.dispatchCommand(type: .insertParagraph)
    }

    private func pressDelete(backwards: Bool) {
        editor.dispatchCommand(type: .deleteCharacter, payload: backwards)
    }

    func testStructuredLoadAndStrictExportRoundTripEverySupportedBlockType() throws {
        let metadata = DocumentMetadata(
            createdAt: Date(timeIntervalSince1970: 1),
            modifiedAt: Date(timeIntervalSince1970: 2),
            version: "blocks-1"
        )
        let input = MarkdownBlockDocument(
            blocks: [
                block("p", .paragraph, "Body"),
                block("h", .heading(level: .h2), "## Heading"),
                block("q", .quote, "> Quote"),
                block("c", .codeBlock, "```\ncode\n```"),
                block("u", .unorderedList, "- One\n- Two"),
                block("o", .orderedList, "3. Three\n4. Four")
            ],
            metadata: metadata
        )

        guard case .success = markdownEditor.loadBlocks(input) else {
            return XCTFail("Structured load failed")
        }
        let output = try exported()

        XCTAssertEqual(output.blocks.map(\.id), input.blocks.map(\.id))
        XCTAssertEqual(output.blocks.map(\.blockType), input.blocks.map(\.blockType))
        XCTAssertEqual(
            output.blocks.map(\.markdown),
            [
                "Body",
                "## Heading",
                "> Quote",
                "```\ncode\n```",
                "- One\n- Two",
                "1. Three\n1. Four"
            ]
        )
        XCTAssertEqual(output.metadata, metadata)
        XCTAssertEqual(output.blocks.count, 6)
    }

    func testStructuredLoadSupportsExplicitEmptyTypedBlocks() throws {
        try load([
            block("p", .paragraph, ""),
            block("h", .heading(level: .h3), "###"),
            block("q", .quote, ">"),
            block("c", .codeBlock, "```\n\n```")
        ])

        let output = try exported()
        XCTAssertEqual(output.blocks.map(\.id), [id("p"), id("h"), id("q"), id("c")])
        XCTAssertEqual(
            output.blocks.map(\.blockType),
            [.paragraph, .heading(level: .h3), .quote, .codeBlock]
        )
    }

    func testStructuredExportFailsWholeOperationForUnsupportedRootNode() throws {
        try load([block("supported", .paragraph, "Body")])
        try editor.update {
            guard let root = getRoot() else {
                throw LexicalError.invariantViolation("Missing root")
            }
            let unsupported = LineBreakNode()
            try root.append([unsupported])
        }

        guard case .failure(.unsupportedRootBlock(index: 1)) = markdownEditor.exportBlocks() else {
            return XCTFail("Expected strict unsupported-root export failure")
        }
    }

    func testStructuredExportFailsForMissingBlockID() throws {
        let headless = Editor.createHeadless(
            editorConfig: EditorConfig(theme: Theme(), plugins: [ListPlugin()])
        )
        let bridge = MarkdownLexicalBridge()
        bridge.connect(to: headless)
        try headless.update {
            guard let root = getRoot() else {
                throw LexicalError.invariantViolation("Missing root")
            }
            for child in root.getChildren() {
                try child.remove()
            }
            try root.append([createParagraphNode()])
        }

        guard case .failure(.missingBlockID(index: 0)) =
                bridge.exportBlocks(metadata: .default) else {
            return XCTFail("Expected strict missing-ID export failure")
        }
    }

    func testStructuredExportFailsForDuplicatedBlockIDs() throws {
        let headless = Editor.createHeadless(
            editorConfig: EditorConfig(theme: Theme(), plugins: [ListPlugin()])
        )
        let bridge = MarkdownLexicalBridge()
        bridge.connect(to: headless)
        try headless.update {
            guard let root = getRoot() else {
                throw LexicalError.invariantViolation("Missing root")
            }
            for child in root.getChildren() {
                try child.remove()
            }
            let first = createParagraphNode()
            let second = createParagraphNode()
            try first.append([createTextNode(text: "First")])
            try second.append([createTextNode(text: "Second")])
            _ = try MarkdownBlockIdentity.setID(id("duplicate"), on: first)
            _ = try MarkdownBlockIdentity.setID(id("duplicate"), on: second)
            try root.append([first, second])
        }

        var actualIDs: [MarkdownBlockID?] = []
        try headless.read {
            actualIDs = getRoot()?.getChildren().map(MarkdownBlockIdentity.id(for:)) ?? []
        }
        XCTAssertEqual(actualIDs, [id("duplicate"), id("duplicate")])

        let result = bridge.exportBlocks(metadata: .default)
        guard case .failure(.duplicateBlockID(let duplicate)) = result else {
            return XCTFail("Expected strict duplicate-ID export failure, got \(result)")
        }
        XCTAssertEqual(duplicate, id("duplicate"))
    }

    func testStructuredLoadRejectsEmptyDocumentAtomically() throws {
        try load([block("before", .paragraph, "Before")])
        let before = try exported()

        guard case .failure(.emptyBlockDocument) = markdownEditor.loadBlocks(
            MarkdownBlockDocument(blocks: [])
        ) else {
            return XCTFail("Expected empty block document failure")
        }
        XCTAssertEqual(try exported(), before)
    }

    func testStructuredLoadRejectsEmptyAndDuplicateIDsAtomically() throws {
        try load([block("before", .paragraph, "Before")])
        let before = try exported()

        guard case .failure(.emptyBlockID(index: 0)) = markdownEditor.loadBlocks(
            MarkdownBlockDocument(blocks: [block(" \n", .paragraph, "Empty ID")])
        ) else {
            return XCTFail("Expected empty ID failure")
        }
        XCTAssertEqual(try exported(), before)

        guard case .failure(.duplicateBlockID(let duplicate)) = markdownEditor.loadBlocks(
            MarkdownBlockDocument(blocks: [
                block("same", .paragraph, "One"),
                block("same", .paragraph, "Two")
            ])
        ) else {
            return XCTFail("Expected duplicate ID failure")
        }
        XCTAssertEqual(duplicate, id("same"))
        XCTAssertEqual(try exported(), before)
    }

    func testStructuredLoadRejectsMultipleTopLevelNodesAtomically() throws {
        try load([block("before", .paragraph, "Before")])
        let before = try exported()

        guard case .failure(.invalidBlockMarkdown(index: 0, reason: _)) =
                markdownEditor.loadBlocks(MarkdownBlockDocument(blocks: [
                    block("bad", .paragraph, "First\n\nSecond")
                ])) else {
            return XCTFail("Expected multi-root block failure")
        }
        XCTAssertEqual(try exported(), before)
    }

    func testStructuredLoadRejectsDeclaredTypeMismatchAtomically() throws {
        try load([block("before", .paragraph, "Before")])
        let before = try exported()

        guard case .failure(.blockTypeMismatch(
            index: 0,
            expected: .quote,
            actual: .paragraph
        )) = markdownEditor.loadBlocks(MarkdownBlockDocument(blocks: [
            block("bad", .quote, "Not a quote")
        ])) else {
            return XCTFail("Expected block type mismatch")
        }
        XCTAssertEqual(try exported(), before)
    }

    func testStructuredLoadRejectsH6InsteadOfCollapsingToH5() throws {
        try load([block("before", .paragraph, "Before")])
        let before = try exported()

        guard case .failure(.invalidBlockMarkdown(index: 0, reason: let reason)) =
                markdownEditor.loadBlocks(MarkdownBlockDocument(blocks: [
                    block("h6", .heading(level: .h6), "###### Six")
                ])),
              reason.contains("6") else {
            return XCTFail("Expected explicit H6 rejection")
        }
        XCTAssertEqual(try exported(), before)
    }

    func testStructuredLoadFailureAfterRootRemovalRestoresExactEditorState() throws {
        try load([
            block("first", .paragraph, "Before"),
            block("second", .quote, "> Selected")
        ])
        try select(blockIndex: 1, offset: 3)
        let beforeState = editor.getEditorState().clone(selection: nil)
        let beforeBlocks = try exported()

        XCTAssertThrowsError(
            try MarkdownImporter.importBlocks(
                MarkdownBlockDocument(blocks: [
                    block("replacement", .heading(level: .h2), "## Replacement")
                ]),
                into: editor,
                afterRootRemoval: { throw TestFailure.injectedLoadFailure }
            )
        ) { error in
            guard case TestFailure.injectedLoadFailure = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        XCTAssertTrue(editor.getEditorState() == beforeState)
        XCTAssertEqual(try exported(), beforeBlocks)
        guard let selection = editor.getEditorState().selection as? RangeSelection else {
            return XCTFail("Expected restored range selection")
        }
        XCTAssertEqual(selection.anchor.offset, 3)
        XCTAssertEqual(selection.focus.offset, 3)
    }

    func testPlainMarkdownReloadKeepsStringBehaviorAndGeneratesFreshIDs() throws {
        let markdown = MarkdownDocument(content: "One\n\nTwo")
        guard case .success = markdownEditor.loadMarkdown(markdown) else {
            return XCTFail("Plain load failed")
        }
        let first = try exportedIDs()
        let firstString = markdownEditor.exportMarkdown().value?.content

        guard case .success = markdownEditor.loadMarkdown(markdown) else {
            return XCTFail("Second plain load failed")
        }
        let second = try exportedIDs()
        XCTAssertEqual(markdownEditor.exportMarkdown().value?.content, firstString)
        XCTAssertEqual(second.count, first.count)
        XCTAssertTrue(Set(first).isDisjoint(with: second))
    }

    func testEnterMiddleAndEndKeepOriginalIDOnLeadingBlockAndMintTrailingID() throws {
        for offset in [2, 5] {
            try load([block("original", .paragraph, "Alpha")])
            try select(blockIndex: 0, offset: offset)
            pressEnter()

            let ids = try exportedIDs()
            XCTAssertEqual(ids.count, 2, "offset \(offset)")
            XCTAssertEqual(ids[0], id("original"), "offset \(offset)")
            XCTAssertNotEqual(ids[1], id("original"), "offset \(offset)")
        }
    }

    func testEnterAtOffsetZeroMintsLeadingEmptyIDAndKeepsContentID() throws {
        try load([block("content", .paragraph, "Alpha")])
        try select(blockIndex: 0, offset: 0)
        pressEnter()

        let output = try exported()
        XCTAssertEqual(output.blocks.count, 2)
        XCTAssertNotEqual(output.blocks[0].id, id("content"))
        XCTAssertEqual(output.blocks[1].id, id("content"))
    }

    func testEnterInEmptyBlockKeepsExistingEmptyIDAndMintsOneAdditionalID() throws {
        try load([block("empty", .paragraph, "")])
        try select(blockIndex: 0, offset: 0)
        pressEnter()

        let ids = try exportedIDs()
        guard ids.count == 2 else {
            return XCTFail("Expected Enter to produce two blocks, got \(ids.count)")
        }
        XCTAssertNotEqual(ids[0], id("empty"))
        XCTAssertEqual(ids[1], id("empty"))
        XCTAssertEqual(Set(ids).count, 2)
    }

    func testEnterInsideListItemDoesNotChangeTopLevelIdentity() throws {
        try load([block("list", .unorderedList, "- Alpha\n- Beta")])
        try select(blockIndex: 0, itemIndex: 0, offset: 2)
        pressEnter()

        let output = try exported()
        XCTAssertEqual(output.blocks.map(\.id), [id("list")])
        XCTAssertEqual(output.blocks.map(\.blockType), [.unorderedList])
        XCTAssertEqual(output.blocks.map(\.markdown), ["- Al\n- pha\n- Beta"])
    }

    func testExitFirstListItemMintsParagraphIDAndKeepsRemainingListID() throws {
        try load([block("list", .unorderedList, "- One\n- Two\n- Three")])
        try makeListItemEmpty(blockIndex: 0, itemIndex: 0)
        pressEnter()

        let output = try exported()
        XCTAssertEqual(output.blocks.map(\.blockType), [.paragraph, .unorderedList])
        XCTAssertNotEqual(output.blocks[0].id, id("list"))
        XCTAssertEqual(output.blocks[1].id, id("list"))
    }

    func testExitMiddleAndLastListItemsKeepLeadingListAndMintExtractedBlocks() throws {
        for itemIndex in [1, 2] {
            try load([block("list", .unorderedList, "- One\n- Two\n- Three")])
            try makeListItemEmpty(blockIndex: 0, itemIndex: itemIndex)
            pressEnter()

            let output = try exported()
            let expectedTypes: [MarkdownBlockType] = itemIndex == 1
                ? [.unorderedList, .paragraph, .unorderedList]
                : [.unorderedList, .paragraph]
            XCTAssertEqual(output.blocks.map(\.blockType), expectedTypes, "item \(itemIndex)")
            XCTAssertEqual(output.blocks.count, expectedTypes.count, "item \(itemIndex)")
            XCTAssertEqual(output.blocks.first?.id, id("list"), "item \(itemIndex)")
            XCTAssertEqual(Set(output.blocks.map(\.id)).count, output.blocks.count)
            XCTAssertFalse(output.blocks.dropFirst().contains { $0.id == id("list") })
        }
    }

    func testExitOnlyListItemConvertsOneToOneAndInheritsListID() throws {
        try load([block("list", .unorderedList, "- One")])
        try makeListItemEmpty(blockIndex: 0, itemIndex: 0)
        pressEnter()

        let output = try exported()
        XCTAssertEqual(output.blocks.map(\.blockType), [.paragraph])
        XCTAssertEqual(output.blocks.map(\.id), [id("list")])
    }

    func testBackspaceMergeKeepsPreviousDestinationID() throws {
        try load([
            block("first", .paragraph, "Alpha"),
            block("second", .paragraph, "Beta")
        ])
        try select(blockIndex: 1, offset: 0)
        pressDelete(backwards: true)

        XCTAssertEqual(try exportedIDs(), [id("first")])
    }

    func testForwardDeleteMergeKeepsCurrentDestinationID() throws {
        try load([
            block("first", .paragraph, "Alpha"),
            block("second", .paragraph, "Beta")
        ])
        try select(blockIndex: 0, offset: 5)
        pressDelete(backwards: false)

        XCTAssertEqual(try exportedIDs(), [id("first")])
    }

    func testAdjacentListMergeKeepsFirstDestinationListID() throws {
        try load([
            block("first-list", .unorderedList, "- One"),
            block("second-list", .unorderedList, "- Two")
        ])
        var beforeCount = 0
        try editor.update {
            guard let root = getRoot(),
                  let first = root.getChildAtIndex(index: 0) as? ListNode,
                  let second = root.getChildAtIndex(index: 1) as? ListNode else {
                throw LexicalError.invariantViolation("Missing lists")
            }
            beforeCount = root.getChildrenSize()
            try mergeLists(list1: first, list2: second)
        }

        let output = try exported()
        XCTAssertEqual(beforeCount, 2)
        XCTAssertEqual(output.blocks.map(\.blockType), [.unorderedList])
        XCTAssertEqual(output.blocks.map(\.markdown), ["- One\n- Two"])
        XCTAssertEqual(output.blocks.map(\.id), [id("first-list")])
    }

    func testMultiBlockPasteMintsEveryIDAndDropsReplacedEmptyTargetID() throws {
        try load([
            block("source-one", .paragraph, "One"),
            block("source-two", .paragraph, "Two"),
            block("empty-target", .paragraph, "")
        ])
        try select(blockIndex: 2, offset: 0)
        let pasteboard = try XCTUnwrap(
            UIPasteboard(name: UIPasteboard.Name("MarkdownBlockIdentityTests"), create: true)
        )
        pasteboard.string = "One\n\nTwo"
        XCTAssertTrue(editor.dispatchCommand(type: .paste, payload: pasteboard))

        let ids = try exportedIDs()
        XCTAssertEqual(ids.count, 4)
        XCTAssertEqual(Set(ids).count, 4)
        XCTAssertEqual(Array(ids.prefix(2)), [id("source-one"), id("source-two")])
        XCTAssertFalse(ids.contains(id("empty-target")))
        XCTAssertTrue(
            Set(ids.suffix(2)).isDisjoint(with: [id("source-one"), id("source-two")])
        )
    }

    func testWholeBlockDeleteRemovesOnlyDeletedID() throws {
        try load([
            block("first", .paragraph, "One"),
            block("deleted", .paragraph, "Two"),
            block("third", .paragraph, "Three")
        ])
        try editor.update {
            guard let node = getRoot()?.getChildAtIndex(index: 1) else {
                throw LexicalError.invariantViolation("Missing delete target")
            }
            try setSelection(NodeSelection(nodes: [node.key]))
        }
        pressDelete(backwards: true)

        let output = try exported()
        XCTAssertEqual(output.blocks.map(\.markdown), ["One", "Three"])
        XCTAssertEqual(output.blocks.map(\.id), [id("first"), id("third")])
    }

    func testOneToOneTypeConversionPreservesID() throws {
        for target in [
            MarkdownBlockType.heading(level: .h2),
            .quote,
            .codeBlock
        ] {
            try load([block("source", .paragraph, "Alpha")])
            try select(blockIndex: 0, offset: 2)
            markdownEditor.setBlockType(target)
            XCTAssertEqual(try exported().blocks.map(\.id), [id("source")], "\(target)")
            XCTAssertEqual(try exported().blocks.map(\.blockType), [target], "\(target)")

            try select(blockIndex: 0, offset: 2)
            markdownEditor.setBlockType(.paragraph)
            XCTAssertEqual(try exported().blocks.map(\.id), [id("source")], "\(target) inverse")
            XCTAssertEqual(try exported().blocks.map(\.blockType), [.paragraph], "\(target) inverse")
        }
    }

    func testManyToOneConversionUsesFirstSourceID() throws {
        try load([
            block("first", .paragraph, "One"),
            block("second", .paragraph, "Two")
        ])
        try selectRange(
            startBlock: 0,
            startOffset: 0,
            endBlock: 1,
            endOffset: 3
        )
        markdownEditor.setBlockType(.unorderedList)

        XCTAssertEqual(try exportedIDs(), [id("first")])
    }

    func testParagraphConversionNextToCompatibleListUsesParagraphID() throws {
        for paragraphFirst in [true, false] {
            let paragraph = block("paragraph", .paragraph, "Paragraph")
            let list = block("list", .unorderedList, "- Existing")
            try load(paragraphFirst ? [paragraph, list] : [list, paragraph])
            let paragraphIndex = paragraphFirst ? 0 : 1
            try select(blockIndex: paragraphIndex, offset: 4)

            markdownEditor.setBlockType(.unorderedList)

            let output = try exported()
            XCTAssertEqual(output.blocks.count, 1, "paragraphFirst \(paragraphFirst)")
            XCTAssertEqual(output.blocks[0].blockType, .unorderedList, "paragraphFirst \(paragraphFirst)")
            XCTAssertEqual(output.blocks[0].id, id("paragraph"), "paragraphFirst \(paragraphFirst)")
            XCTAssertEqual(
                output.blocks[0].markdown,
                paragraphFirst ? "- Paragraph\n- Existing" : "- Existing\n- Paragraph",
                "paragraphFirst \(paragraphFirst)"
            )
        }
    }

    func testOneToManyConversionKeepsSourceIDOnContentLineageAndMintsOthers() throws {
        try load([block("list", .unorderedList, "- One\n- Two\n- Three")])
        try selectRange(
            startBlock: 0,
            startItem: 0,
            startOffset: 0,
            endBlock: 0,
            endItem: 2,
            endOffset: 5
        )
        markdownEditor.setBlockType(.paragraph)

        let ids = try exportedIDs()
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(ids[0], id("list"))
        XCTAssertEqual(Set(ids).count, 3)
    }

    func testMoveReorderPreservesEveryID() throws {
        try load([
            block("first", .paragraph, "One"),
            block("second", .paragraph, "Two"),
            block("third", .paragraph, "Three")
        ])
        try editor.update {
            guard let root = getRoot(),
                  let third = root.getChildAtIndex(index: 2) else {
                throw LexicalError.invariantViolation("Missing move target")
            }
            if let first = root.getFirstChild() {
                _ = try first.insertBefore(nodeToInsert: third)
            }
        }

        XCTAssertEqual(try exportedIDs(), [id("third"), id("first"), id("second")])
    }

    func testUndoRestoresExactPreOperationIDsOrderAndTypes() throws {
        try load([block("original", .paragraph, "Alpha")])
        try select(blockIndex: 0, offset: 2)
        pressEnter()

        markdownEditor.undo()
        let restored = try exported()
        XCTAssertEqual(restored.blocks.map(\.id), [id("original")])
        XCTAssertEqual(restored.blocks.map(\.blockType), [.paragraph])
    }

    func testRedoRestoresOriginalGeneratedIDsWithoutReminting() throws {
        try load([block("original", .paragraph, "Alpha")])
        try select(blockIndex: 0, offset: 2)
        pressEnter()
        let generated = try exported()

        markdownEditor.undo()
        markdownEditor.redo()
        let restored = try exported()
        XCTAssertEqual(restored.blocks.map(\.id), generated.blocks.map(\.id))
        XCTAssertEqual(restored.blocks.map(\.blockType), generated.blocks.map(\.blockType))
    }

    func testStructureObserverPublishesOneStructuredChangeAndIgnoresTextOnlyEdit() throws {
        var changes: [MarkdownBlockStructureChange] = []
        let observation = markdownEditor.observeBlockStructure {
            changes.append($0)
        }

        try load([
            block("one", .paragraph, "One"),
            block("two", .quote, "> Two")
        ])
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes[0].current.map(\.id), [id("one"), id("two")])

        try select(blockIndex: 0, offset: 3)
        editor.dispatchCommand(type: .insertText, payload: "!")
        XCTAssertEqual(changes.count, 1)
        observation.cancel()
    }

    func testPlainEditWithoutObserversDoesNoStructuredTraversalOrExport() throws {
        guard case .success = markdownEditor.loadMarkdown(MarkdownDocument(content: "Plain")) else {
            return XCTFail("Plain load failed")
        }
        let traversalCount = markdownEditor.blockStructureTraversalCountForTesting
        let publishCount = markdownEditor.blockStructurePublishCountForTesting
        let structuredExportCount = markdownEditor.structuredExportCountForTesting

        try select(blockIndex: 0, offset: 5)
        editor.dispatchCommand(type: .insertText, payload: "!")
        _ = markdownEditor.exportMarkdown()

        XCTAssertEqual(markdownEditor.blockStructureTraversalCountForTesting, traversalCount)
        XCTAssertEqual(markdownEditor.blockStructurePublishCountForTesting, publishCount)
        XCTAssertEqual(markdownEditor.structuredExportCountForTesting, structuredExportCount)
    }
}
