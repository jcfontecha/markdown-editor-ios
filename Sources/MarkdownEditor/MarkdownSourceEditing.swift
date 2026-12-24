/*
 * MarkdownSourceEditing
 *
 * What the editor does differently with `SourceFormatting.preserved`: lines are split, joined, pasted and turned into headings
 * and lists by `MarkdownPage`, and put into Lexical's nodes by `MarkdownSourceDocument`. Letters, input methods and selection
 * are Lexical's own, as ever.
 */

import Lexical
import LexicalListPlugin
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// How a stretch of the Markdown stands out from the rest. Nothing of it is in the text, and it is gone when the text changes.
public struct MarkdownMark {
    /// In UTF-16 of the exported Markdown.
    public let range: NSRange
    /// Bullets have the color of the start of their line.
    public let textColor: PlatformColor?
    /// Behind the words, with round corners.
    public let background: PlatformColor?

    public init(range: NSRange, textColor: PlatformColor? = nil, background: PlatformColor? = nil) {
        (self.range, self.textColor, self.background) = (range, textColor, background)
    }
}

/// Room kept open below a paragraph, with a view over it that stands for something on its way there.
///
/// Nothing of it is in the text: not in what is exported or copied, and not in the undo history. It moves with its paragraph as the
/// text changes. While the paragraph is deleted there is no gap, and there is again when an undo brings it back.
public struct MarkdownGap {
    /// In UTF-16 of the exported Markdown: anywhere in the paragraph, or in the line breaks after it.
    public let place: Int
    public let height: CGFloat
    /// Gets the width of the text and the height of the gap, and the touches there. VoiceOver reads its `accessibilityLabel` where it
    /// stands on the page.
    public let view: PlatformView

    public init(after place: Int, height: CGFloat, view: PlatformView) {
        (self.place, self.height, self.view) = (place, height, view)
    }
}

extension MarkdownEditorContentView {
    /// Changes the page to what this says, where it is different: what isn't stays as it is, the caret and the place it is scrolled
    /// to included.
    ///
    /// Without `SourceFormatting.preserved` it loads the document.
    /// - Parameter isUndoable: `undo()` takes back all of the change at once and nothing else, and what was typed before can still be
    ///   taken back after it. Otherwise there is no way back to what was there before.
    /// - Returns: False when an input method is still putting letters together. Nothing is changed then.
    @discardableResult
    public func updateMarkdown(_ markdown: String, isUndoable: Bool = false) -> Bool {
        guard textView.markedTextRange == nil else { return false }
        if isUndoable, exportMarkdown().value?.content == markdown { return true }
        guard let source else { return loadMarkdown(MarkdownDocument(content: markdown), isUndoable: isUndoable).value != nil }
        let wasProgrammaticLoad = isProgrammaticLoad
        isProgrammaticLoad = !isUndoable
        defer { isProgrammaticLoad = wasProgrammaticLoad }
        historyStep = isUndoable ? .own : nil
        do {
            try lexicalView.editor.update {
                let old = source.lines(), selection = source.selection(in: old), format = (try getSelection() as? RangeSelection)?.format ?? TextFormat()
                let new = MarkdownSource(markdown, syntax: source.syntax)
                let identity = MarkdownBlockIdentity.captureRoot()
                let now = try source.replace(old, with: new, isRead: true)
                try MarkdownBlockIdentity.reconcileRoot(from: identity, mode: .inheritReplacements)
                followGaps(from: old)
                guard let selection else { return }
                func moved(_ spot: MarkdownPage.Spot) -> MarkdownPage.Spot {
                    guard let row = now[spot.row] else {
                        // Its line is gone: the end of the one before.
                        let above = now[..<spot.row].last { $0 != nil } ?? nil
                        return above.map { .init(row: $0, offset: new.rows[$0].text.utf16.count) } ?? .init(row: 0, offset: 0)
                    }
                    let before = Array(old[spot.row].row.text.utf16), after = Array(new.rows[row].text.utf16)
                    let start = zip(before, after).prefix { $0 == $1 }.count
                    guard spot.offset > start else { return .init(row: row, offset: spot.offset) }
                    let end = zip(before.dropFirst(start).reversed(), after.dropFirst(start).reversed()).prefix { $0 == $1 }.count
                    return .init(row: row, offset: max(start, after.count - min(end, before.count - spot.offset)))
                }
                try source.select(moved(selection.anchor), moved(selection.focus), in: source.lines(), format: format)
            }
        } catch {
            historyStep = nil
            delegate?.markdownEditor(self, didEncounterError: .invalidMarkdown(error.localizedDescription))
            return false
        }
        if !isUndoable {
            undoStack.removeAll()
            redoStack.removeAll()
            lastHistoryChangeAt = nil
        }
        lexicalView.showPlaceholderText()
        return true
    }

    /// Makes stretches of the text stand out, instead of any before. Only with `SourceFormatting.preserved`.
    public func setMarks(_ marks: [MarkdownMark]) {
        guard source != nil else { return }
        let places = marks.isEmpty ? [] : textRanges(ofMarkdown: marks.map(\.range))
        lexicalView.setRenderingAttributes(zip(marks, places).flatMap { mark, ranges in
            var attributes: [NSAttributedString.Key: Any] = [:]
            if let color = mark.textColor { attributes[.foregroundColor] = color }
            if let color = mark.background { attributes[.markdownMark] = color }
            return ranges.map { RenderingAttributes(range: $0, attributes: attributes) }
        })
    }

    /// Keeps gaps open below paragraphs, instead of any before. Several below one paragraph stand in the order given. Only with
    /// `SourceFormatting.preserved`.
    ///
    /// A gap needs a new place only when it is to stand below another paragraph, and setting the same ones again changes nothing.
    public func setGaps(_ gaps: [MarkdownGap]) {
        guard let source, let keys = try? source.read(lexicalView.editor, { source.keys(at: gaps.map(\.place), in: $0) }) else { return }
        self.gaps = zip(gaps, keys).map { ($0, [$1]) }
        showGaps()
        // The page is higher or lower now.
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    func showGaps() {
        lexicalView.setParagraphSpaces(gaps.map { gap, keys in
            let key = keys.last { lexicalView.editor.characterRange(forNodeKey: $0) != nil } ?? keys[keys.count - 1]
            return ParagraphSpace(key: key, height: gap.height, view: gap.view)
        })
    }

    /// A paragraph that becomes a list item or a heading is another node after it, and an undo brings back the one before.
    private func followGaps(from old: [MarkdownSourceDocument.Line]) {
        guard !gaps.isEmpty, let source else { return }
        let before = old.map(\.key), now = source.lines().map(\.key)
        let start = zip(before, now).prefix { $0 == $1 }.count
        let end = zip(before.dropFirst(start).reversed(), now.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        for index in gaps.indices {
            guard let line = before.lastIndex(where: gaps[index].keys.contains), !now.contains(before[line]) else { continue }
            let place = now.count - (before.count - line)
            guard (start..<now.count - end).contains(place), !before.contains(now[place]) else { continue }
            gaps[index].keys.append(now[place])
        }
    }

    internal var renderingAttributesForTesting: [RenderingAttributes] { lexicalView.renderingAttributes }

    /// Where stretches of the Markdown are in the text view. What doesn't show has no place in it, so one can be several or none.
    /// Only with `SourceFormatting.preserved`.
    public func textRanges(ofMarkdown ranges: [NSRange]) -> [[NSRange]] {
        guard let source, let found = try? source.read(lexicalView.editor, { source.shown(ranges, in: $0) }) else { return ranges.map { _ in [] } }
        return found
    }

    // MARK: - Changing lines

    func importSource(_ markdown: String, to source: MarkdownSourceDocument) throws {
        source.forget()
        try lexicalView.editor.update {
            for child in getRoot()?.getChildren() ?? [] { try child.remove() }
            let new = MarkdownSource(markdown, syntax: source.syntax)
            try source.replace([], with: new)
            let end = MarkdownPage.Spot(row: new.rows.count - 1, offset: new.rows.last?.text.utf16.count ?? 0)
            try source.select(end, end, in: source.lines(), format: TextFormat())
        }
    }

    /// Changes the lines, as one step of the undo history.
    /// - Parameter isPlain: The words typed next have no look, whatever is in front of them.
    /// - Returns: Whether that was for it to do.
    @discardableResult
    func edit(_ step: HistoryStep, isPlain: Bool = false, _ change: (inout MarkdownPage) -> Bool) -> Bool {
        guard let source, textView.markedTextRange == nil else { return false }
        var isDone = false
        do {
            try lexicalView.editor.update {
                let lines = source.lines(), now = source.source(of: lines)
                guard let selection = source.selection(in: lines) else { return }
                var page = MarkdownPage(rows: now.rows, anchor: selection.anchor, focus: selection.focus, syntax: source.syntax)
                guard change(&page) else { return }
                isDone = true
                guard page.rows != now.rows else { return }
                historyStep = step
                needsSelectionSync = true
                let format = (try getSelection() as? RangeSelection)?.format ?? TextFormat(), identity = MarkdownBlockIdentity.captureRoot()
                try source.replace(lines, with: MarkdownSource(head: now.head, rows: page.rows))
                try source.select(page.anchor, page.focus, in: source.lines(), format: isPlain ? TextFormat() : page.look.map(TextFormat.init) ?? format)
                try MarkdownBlockIdentity.reconcileRoot(from: identity, mode: .inheritReplacements)
                followGaps(from: lines)
            }
        } catch {
            historyStep = nil
            delegate?.markdownEditor(self, didEncounterError: .invalidMarkdown(error.localizedDescription))
            return isDone
        }
        return isDone
    }

    /// The text has what was typed or changed by now.
    func finishSourceEdit() {
        guard source != nil else { return }
        if needsSelectionSync {
            needsSelectionSync = false
            // The caret is where it should be, and setting it again would give it the look of the words around it.
            syncUIKitTypingAttributesFromCaret()
            updatePlaceholder()
            lexicalView.showPlaceholderText()
        }
        guard let mark = typedMark else { return }
        typedMark = nil
        if mark == " " { edit(.own) { $0.readMarker() } } else { edit(.own, isPlain: true) { $0.readMarks() } }
    }

    // MARK: - What comes from the keyboard

    /// - Returns: False when it is text like any other, which Lexical puts in.
    func insertInSource(_ text: String) -> Bool {
        guard let source else { return false }
        if text != "\n", text.contains(where: \.isNewline) { return edit(.own) { $0.paste(text); return true } }
        if text != "\n", isOverLines { edit(.typing) { $0.removeRows() } }
        let marks = " " + (source.syntax.emphasis ? "*_" : "") + (source.syntax.inlineCode ? "`~" : "") + (source.syntax.links ? ")" : "")
        typedMark = text.last.flatMap { marks.contains($0) ? String($0) : nil }
        return false
    }

    /// The caret goes with the letter before it, as in any text view, and Lexical has it with the one after.
    func anchorSelectionInSource() {
        guard let selection = try? getSelection() as? RangeSelection else { return }
        if selection.isCollapsed() {
            guard selection.anchor.type == .text, selection.anchor.offset == 0,
                  let before = (try? selection.anchor.getNode())?.getPreviousSibling() as? TextNode else { return }
            for point in [selection.anchor, selection.focus] { point.updatePoint(key: before.key, offset: before.getTextPartSize(), type: .text) }
            selection.format = before.getFormat()
        } else {
            try? selection.excludeEmptyEdges()
            if let first = try? selection.getNodes().first as? TextNode { selection.format = first.getFormat() }
        }
    }

    /// Text like any other. The caret goes on with the look it had, which Lexical forgets when that isn't the one of the words
    /// around it.
    func typeInSource(_ text: String) -> Bool {
        guard textView.markedTextRange == nil, let selection = try? getSelection() as? RangeSelection else { return false }
        let format = selection.format
        do { try selection.insertText(text) } catch { return false }
        (try? getSelection() as? RangeSelection)?.format = format
        lexicalView.showPlaceholderText()
        return true
    }

    /// - Returns: False when it is in a line, where Lexical takes it out.
    func deleteInSource(isBackwards: Bool) -> Bool {
        if isOverLines { return edit(.typing) { $0.removeRows() } }
        let text = textView.storage.string as NSString, place = textView.selectedRange
        guard isBackwards, place.length == 0 else { return false }
        let isStart = place.location == 0 || [0x0A, 0x200B].contains(text.character(at: place.location - 1))
        return isStart && edit(.typing) { $0.joinBack() }
    }

    private var isOverLines: Bool {
        let range = textView.selectedRange
        return range.length > 0 && (textView.storage.string as NSString).rangeOfCharacter(from: .newlines, range: range).location != NSNotFound
    }

    func pasteInSource(_ pasteboard: PlatformPasteboard) -> Bool {
        let markdown = pasteboard.contents(as: Self.markdownType).flatMap { String(data: $0, encoding: .utf8) }
        guard let text = markdown ?? pasteboard.text, !text.isEmpty else { return true }
        return edit(.own) { $0.paste(text); return true }
    }

    private static let markdownType = "net.daringfireball.markdown"

    private func copySource(to payload: Any?) -> Bool {
        guard let source, let pasteboard = payload as? PlatformPasteboard,
              let selected = try? source.read(lexicalView.editor, { lines in
                  source.selection(in: lines).map { MarkdownPage(rows: lines.map(\.row), anchor: $0.anchor, focus: $0.focus, syntax: source.syntax).selected }
              }), !selected.words.isEmpty else { return true }
        pasteboard.set(selected.words, and: Data(selected.markdown.utf8), as: Self.markdownType)
        return true
    }

    func registerSourceCommandHandlers() {
        func register(_ type: CommandType, _ listener: @escaping (MarkdownEditorContentView, Any?) -> Bool) {
            commandHandlers.append(lexicalView.editor.registerCommand(type: type, listener: { [weak self] payload in
                guard let self else { return false }
                return listener(self, payload)
            }, priority: .High))
        }
        register(.copy) { $0.copySource(to: $1) }
        register(.cut) { view, pasteboard in
            _ = view.copySource(to: pasteboard)
            return view.edit(.own) { $0.paste(""); return true }
        }
        register(.insertLineBreak) { view, _ in view.edit(.typing) { $0.breakLine(isClose: true) } }
        for type in [CommandType.deleteWord, .deleteLine] {
            register(type) { view, payload in view.deleteInSource(isBackwards: payload as? Bool ?? true) }
        }
    }

    // MARK: - Buttons

    /// - Returns: False when it is about a quote or code, which aren't lines.
    func setBlockTypeInSource(_ type: MarkdownBlockType) -> Bool {
        guard let source else { return false }
        let syntax = source.syntax
        let (kind, isOn): (MarkdownRow.Kind, Bool) = switch type {
        case .paragraph: (.paragraph, true)
        case .heading(let level): (.heading(level.rawValue), syntax.headings)
        case .unorderedList: (.bullet, syntax.bullets)
        case .orderedList: (.number, syntax.numbers)
        case .quote: (.quote, syntax.quotes)
        case .codeBlock: (.code, syntax.codeBlocks)
        }
        guard isOn else {
            delegate?.markdownEditor(self, didEncounterError: .unsupportedFeature("This kind of block isn't switched on"))
            return true
        }
        return edit(.own) { $0.set(kind) }
    }
}

extension NSAttributedString.Key {
    static let markdownMark = NSAttributedString.Key("markdownMark")
}

private extension TextFormat {
    init(_ format: InlineFormatting) {
        self.init()
        (bold, italic) = (format.contains(.bold), format.contains(.italic))
        (strikethrough, code) = (format.contains(.strikethrough), format.contains(.code))
    }
}

extension LexicalView {
    /// Draws the backgrounds of marks.
    func drawMarks() {
        try? editor.registerCustomDrawing(customAttribute: .markdownMark, layer: .background, granularity: .characterRuns) { _, color, layout, _, characters, _, rect, _ in
            guard let color = color as? PlatformColor, rect.width > 0 else { return }
            let height = (layout.textStorage?.attribute(.fixedLineHeight, at: characters.location, effectiveRange: nil) as? CGFloat) ?? rect.height
            color.setFill()
            PlatformBezierPath(roundedRect: CGRect(x: rect.minX - 4, y: rect.minY + 1, width: rect.width + 8, height: height - 2), cornerRadius: 5).fill()
        }
    }
}
