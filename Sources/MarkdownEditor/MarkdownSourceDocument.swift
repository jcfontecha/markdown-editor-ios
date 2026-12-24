#if canImport(UIKit)
/*
 * MarkdownSourceDocument
 *
 * The bridge between `MarkdownSource` and Lexical's nodes, for `SourceFormatting.preserved`: it makes nodes of rows, reads them
 * back, and remembers what each block was read from. Lexical stays the source of truth: a block that isn't what it was read as
 * any more is written from its nodes.
 *
 * Everything but `markdown(of:)` and `read(_:)` runs inside of an editor's read or update.
 */

import Foundation
import Lexical
import LexicalLinkPlugin
import LexicalListPlugin

final class MarkdownSourceDocument {
    let syntax: MarkdownSyntax
    private let spacing: SpacingTheme

    /// A block as it is now: the node of its line, and what it is written as.
    struct Line {
        let key: NodeKey
        /// The block it is in: its own, or that of its list.
        let block: NodeKey
        var row: MarkdownRow
        /// Its text in the text view, with the invisible anchors of empty blocks.
        let shown: String
    }

    private struct Origin: Equatable {
        var row: MarkdownRow
        /// Its text as it is compared with that of the nodes.
        var runs: [MarkdownRun]
        /// The line breaks after it are only its own while these are its neighbors.
        var next: NodeKey?
        var previous: NodeKey?
    }

    /// What each block was read from, the latest last. Keys are never used twice, so what an undo brings back is still known.
    private var origins: [NodeKey: [Origin]] = [:]
    /// What stood in front of the first line.
    private var heads: [NodeKey: String] = [:]

    init(syntax: MarkdownSyntax, spacing: SpacingTheme) {
        self.syntax = syntax
        self.spacing = spacing
    }

    // MARK: - Reading the nodes

    func read<Result>(_ editor: Editor, _ body: ([Line]) throws -> Result) throws -> Result {
        var result: Result?
        try editor.read { result = try body(self.lines()) }
        guard let result else { throw MarkdownEditorError.editorStateCorrupted }
        return result
    }

    func source(of lines: [Line]) -> MarkdownSource { MarkdownSource(head: headNow(lines), rows: lines.map(\.row)) }

    private func headNow(_ lines: [Line]) -> String { lines.first.flatMap { heads[$0.key] } ?? "" }

    /// What a block that looks like this was read from, or at least one like it.
    private func origin(of key: NodeKey, _ kind: MarkdownRow.Kind, _ runs: [MarkdownRun], next: NodeKey?) -> (Origin, isSame: Bool)? {
        guard let all = origins[key] else { return nil }
        if let last = all.last, last.next == next, last.runs == runs, Self.isAlike(last.row.kind, kind) { return (last, true) }
        let known = all.reversed().filter { Self.isAlike($0.row.kind, kind) }
        let same = known.filter { $0.runs == runs }
        return (same.first { $0.next == next } ?? same.first).map { ($0, true) } ?? (known.first { $0.next == next } ?? known.first).map { ($0, false) }
    }

    func lines() -> [Line] {
        var nodes: [(ElementNode, MarkdownRow.Kind, block: NodeKey, start: Int)] = []
        for child in getRoot()?.getChildren() ?? [] {
            if let list = child as? ListNode {
                let kind = list.getListType() == .number ? MarkdownRow.Kind.number : .bullet
                for item in Self.items(of: list) { nodes.append((item, kind, list.key, list.getStart())) }
            } else if let element = child as? ElementNode {
                nodes.append((element, Self.kind(of: element), element.key, 0))
            }
        }

        var lines: [Line] = [], number = 0, wasRead = false
        /// Whether the numbers of this list are still those it was read with.
        var isCounted = true
        lines.reserveCapacity(nodes.count)
        for (index, (node, kind, block, start)) in nodes.enumerated() {
            let isFirst = index == 0 || nodes[index - 1].block != block
            let previous = index > 0 ? nodes[index - 1].0.key : nil, next = index + 1 < nodes.count ? nodes[index + 1].0.key : nil
            let runs = Self.runs(of: node), merged = Self.clean(runs), shown = runs.map(\.text).joined()
            let known = origin(of: node.key, kind, merged, next: next), origin = known?.0
            number = isFirst ? max(start, 0) : number + 1
            isCounted = origin != nil && (isFirst || isCounted && origin?.previous == previous)

            var row: MarkdownRow
            if let origin, known?.isSame == true, kind != .number || isCounted {
                row = origin.row
            } else {
                let marker: String = switch kind {
                case .number: isCounted ? origin!.row.marker : "\(number). "
                case .bullet: origin?.row.marker ?? (isFirst ? nil : lines.last?.row.marker) ?? "- "
                case .heading(let level): origin?.row.marker ?? String(repeating: "#", count: level) + " "
                case .code: origin?.row.marker ?? ""
                case .paragraph, .quote: ""
                }
                row = MarkdownSource.written(origin?.row.kind ?? kind, marker: marker, runs: merged, syntax: syntax)
            }
            row.gap = if let origin, origin.next == next { origin.row.gap } else { next != nil && Self.isClose(node) ? "\n" : "" }
            // Between two lines that are as they were read, so is what is between them.
            let isRead = known?.isSame == true
            defer { wasRead = isRead && origin?.next == next }
            if index > 0, !wasRead || !isRead { lines[index - 1].row.gap = MarkdownSource.gap(after: lines[index - 1].row, before: row, like: lines[index - 1].row.gap) }
            if next == nil, !isRead, row.source.isEmpty { row.gap = "" }
            lines.append(Line(key: node.key, block: block, row: row, shown: shown))
        }
        return lines
    }

    private static func items(of list: ListNode) -> [ListItemNode] {
        list.getChildren().compactMap { $0 as? ListItemNode }.flatMap { item in
            (item.getFirstChild() as? ListNode).map(items) ?? [item]
        }
    }

    private static func kind(of node: ElementNode) -> MarkdownRow.Kind {
        switch markdownBlockType(for: node) {
        case .heading(let level): .heading(level.rawValue)
        case .quote: .quote
        case .codeBlock: .code
        default: .paragraph
        }
    }

    /// The editor has no sixth level and shows it as the fifth.
    private static func isAlike(_ one: MarkdownRow.Kind, _ other: MarkdownRow.Kind) -> Bool {
        if case .heading(let a) = one, case .heading(let b) = other { return min(a, 5) == min(b, 5) }
        return one == other
    }

    private static func runs(of node: Node, url: String? = nil) -> [MarkdownRun] {
        if let text = node as? TextNode {
            let is_ = text.getFormat()
            var format: InlineFormatting = []
            if is_.bold { format.insert(.bold) }
            if is_.italic { format.insert(.italic) }
            if is_.strikethrough { format.insert(.strikethrough) }
            if is_.code { format.insert(.code) }
            return [MarkdownRun(text: text.getTextPart(), format: format, url: url)]
        }
        if node is LineBreakNode { return [MarkdownRun(text: "\n", url: url)] }
        let url = (node as? LinkNode)?.getURL() ?? url
        return (node as? ElementNode)?.getChildren().flatMap { runs(of: $0, url: url) } ?? []
    }

    private static let anchor = emptyTextCaretAnchor.utf16.first!
    private static func isAnchor(_ unit: UInt16) -> Bool { unit == anchor }

    /// Without the invisible anchors the editor puts in empty blocks.
    private static func clean(_ runs: [MarkdownRun]) -> [MarkdownRun] {
        MarkdownRun.merged(runs.map { run in
            guard run.text.utf16.contains(where: isAnchor) else { return run }
            var run = run
            run.text = run.text.replacingOccurrences(of: emptyTextCaretAnchor, with: "")
            return run
        })
    }

    // MARK: - Places

    /// For each unit of a line's text in the text view, where it is in the line's Markdown. Anchors are nowhere.
    static func places(in line: Line) -> [Int?] {
        var units = line.row.runs.flatMap { run in run.text.utf16.enumerated().map { ($0.element, run.place + $0.offset) } }[...]
        return line.shown.utf16.map { unit in
            while unit != anchor, units.first?.0 == anchor { units.removeFirst() }
            guard units.first?.0 == unit else { return nil }
            return units.removeFirst().1
        }
    }

    /// Where stretches of the Markdown are in the text view. What doesn't show has no place there.
    func shown(_ ranges: [NSRange], in lines: [Line]) -> [[NSRange]] {
        var found = [[NSRange]](repeating: [], count: ranges.count), (start, top) = (headNow(lines).utf16.count, 0)
        for line in lines {
            let end = start + line.row.source.utf16.count
            let here = ranges.indices.filter { ranges[$0].location < end && ranges[$0].upperBound > start }
            if !here.isEmpty {
                let places = Self.places(in: line)
                for index in here {
                    for (offset, place) in places.enumerated() {
                        guard let place, ranges[index].contains(start + place) else { continue }
                        if let last = found[index].last, last.upperBound == top + offset {
                            found[index][found[index].count - 1].length += 1
                        } else {
                            found[index].append(NSRange(location: top + offset, length: 1))
                        }
                    }
                }
            }
            start = end + line.row.gap.utf16.count
            top += line.shown.utf16.count + 1
        }
        return found
    }

    /// The lines that places in the Markdown are in, or in the line breaks after.
    func keys(at places: [Int], in lines: [Line]) -> [NodeKey] {
        var (starts, end) = ([Int](), headNow(lines).utf16.count)
        for line in lines {
            starts.append(end)
            end += line.row.source.utf16.count + line.row.gap.utf16.count
        }
        return lines.isEmpty ? [] : places.map { place in lines[starts.lastIndex { $0 <= place } ?? 0].key }
    }

    // MARK: - The caret

    /// Where the selection is, in lines and in their text without anchors.
    func selection(in lines: [Line]) -> (anchor: MarkdownPage.Spot, focus: MarkdownPage.Spot)? {
        guard let selection = try? getSelection() as? RangeSelection else { return nil }
        let indices = Dictionary(uniqueKeysWithValues: lines.enumerated().map { ($0.element.key, $0.offset) })
        func spot(_ point: Point) -> MarkdownPage.Spot? {
            guard var node: Node = try? point.getNode() else { return nil }
            var offset = point.offset
            if point.type == .element, indices[node.key] == nil {
                // In a list or the page itself: the start of the line that is there, or the end of the last one.
                let children = (node as? ElementNode)?.getChildren() ?? []
                guard let child = children.indices.contains(offset) ? children[offset] : children.last else { return nil }
                let isEnd = !children.indices.contains(offset)
                let keys = (child as? ListNode).map { Self.items(of: $0).map(\.key) } ?? [child.key]
                guard let line = (isEnd ? keys.last : keys.first).flatMap({ indices[$0] }) else { return nil }
                return .init(row: line, offset: isEnd ? lines[line].row.text.utf16.count : 0)
            }
            if point.type == .element { offset = ((node as? ElementNode)?.getChildren().prefix(offset) ?? []).reduce(0) { $0 + Self.length(of: $1) } }
            while indices[node.key] == nil {
                var sibling = node.getPreviousSibling()
                while let one = sibling { offset += Self.length(of: one); sibling = one.getPreviousSibling() }
                guard let parent = node.getParent() else { return nil }
                node = parent
            }
            let line = indices[node.key]!
            return .init(row: line, offset: Self.places(in: lines[line]).prefix(offset).reduce(0) { $0 + ($1 == nil ? 0 : 1) })
        }
        guard let anchor = spot(selection.anchor), let focus = spot(selection.focus) else { return nil }
        return (anchor, focus)
    }

    func select(_ anchor: MarkdownPage.Spot, _ focus: MarkdownPage.Spot, in lines: [Line], format: TextFormat) throws {
        func point(_ spot: MarkdownPage.Spot) -> Point? {
            guard lines.indices.contains(spot.row), let line: ElementNode = getNodeByKey(key: lines[spot.row].key) else { return nil }
            // Anchors in front of the place are stepped over, but not those of an empty line.
            var left = spot.offset, units = 0
            if left > 0 { for place in Self.places(in: lines[spot.row]) where left > 0 { units += 1; if place != nil { left -= 1 } } }
            var last: Point?
            for leaf in Self.leaves(of: line) {
                let length = Self.length(of: leaf)
                if leaf is TextNode {
                    if units <= length { return Point(key: leaf.key, offset: units, type: .text) }
                    last = Point(key: leaf.key, offset: length, type: .text)
                } else if units == 0, let parent = leaf.getParent(), let index = leaf.getIndexWithinParent() {
                    return Point(key: parent.key, offset: index, type: .element)
                }
                units -= length
            }
            return last ?? Point(key: line.key, offset: line.getChildrenSize(), type: .element)
        }
        guard let anchor = point(anchor), let focus = point(focus) else { return }
        try setSelection(RangeSelection(anchor: anchor, focus: focus, format: format))
    }

    private static func leaves(of node: Node) -> [Node] { (node as? ElementNode)?.getChildren().flatMap(leaves) ?? [node] }
    private static func length(of node: Node) -> Int { leaves(of: node).reduce(0) { $0 + (($1 as? TextNode)?.getTextContentSize() ?? 1) } }

    // MARK: - Writing the nodes

    /// Puts another text in place of the one there is. Blocks that are the same in both keep their nodes, and one that changed
    /// keeps its block when it can.
    /// - Parameter isRead: The text comes from outside, where marks that were typed and left alone can't be told from others: lines
    ///   that are written the same are the same.
    /// - Returns: Where the lines of before are now.
    @discardableResult
    func replace(_ old: [Line], with source: MarkdownSource, isRead: Bool = false) throws -> [Int?] {
        guard let root = getRoot() else { throw MarkdownEditorError.editorStateCorrupted }
        let children = root.getChildren(), rows = old.map(\.row), new = Self.blocks(of: source.rows)
        var blocks: [(node: Node, lines: Range<Int>)] = [], next = 0
        for child in children {
            let end = old[next...].firstIndex { $0.block != child.key } ?? old.count
            blocks.append((child, next..<end))
            next = end
        }
        func isSame(_ one: MarkdownRow, _ other: MarkdownRow) -> Bool { one.source == other.source && (isRead || one.runs == other.runs) }
        func isSame(_ one: ArraySlice<MarkdownRow>, _ other: ArraySlice<MarkdownRow>) -> Bool {
            one.count == other.count && one.first?.kind == other.first?.kind && zip(one, other).allSatisfy(isSame)
        }
        func likeness(_ one: ArraySlice<MarkdownRow>, _ other: ArraySlice<MarkdownRow>) -> Int? {
            guard let one = one.first, let other = other.first, Self.isAlike(one.kind, other.kind) else { return nil }
            return Self.likeness(one, other)
        }
        let ways = Self.align(blocks.map { rows[$0.lines] }, new.map { source.rows[$0] }, isSame: isSame, likeness: likeness)

        var keys: [NodeKey] = [], from: [Int: Int] = [:], last: Node?
        for (way, block) in zip(ways, new) {
            let node: Node
            if let place = way.old {
                node = blocks[place].node
                let before = blocks[place].lines
                if way.isSame {
                    for (offset, line) in before.enumerated() { from[block.lowerBound + offset] = line }
                    keys += old[before].map(\.key)
                } else if let list = node as? ListNode {
                    try fill(list, with: source.rows[block], from: Array(old[before]), isSame: isSame, &keys) { from[block.lowerBound + $0] = before.lowerBound + $1 }
                } else if let element = node as? ElementNode {
                    try fill(element, with: source.rows[block.lowerBound])
                    from[block.lowerBound] = before.lowerBound
                    keys.append(element.key)
                }
            } else {
                node = try make(source.rows[block], &keys)
                if let last { _ = try last.insertAfter(nodeToInsert: node) } else if let first = root.getFirstChild() { _ = try first.insertBefore(nodeToInsert: node) } else { try root.append([node]) }
            }
            last = node
        }
        let left = Set(ways.compactMap { $0.old })
        for (index, block) in blocks.enumerated() where !left.contains(index) { try block.node.remove() }

        for (index, key) in keys.enumerated() {
            guard let node: ElementNode = getNodeByKey(key: key) else { continue }
            let row = source.rows[index], next = index + 1 < keys.count ? source.rows[index + 1] : nil
            try setSpace(node, isInList: row.kind.isList && row.kind == next?.kind, gap: next == nil ? nil : row.gap)
        }
        remember(source, keys: keys, old: isRead ? old : [], from: isRead ? from : [:])
        var now = [Int?](repeating: nil, count: old.count)
        for (index, line) in from { now[line] = index }
        return now
    }

    /// Two lines without a blank one between them stand close to each other.
    private static func isClose(_ node: Node) -> Bool { node.getAdditionalBlockLevelAttributes().map { $0.marginBottom < 0 } ?? false }

    /// Items with a blank line between them stand as far apart as paragraphs do.
    private func setSpace(_ node: ElementNode, isInList: Bool, gap: String?) throws {
        let own = node is ListItemNode ? spacing.listSpacing : node is HeadingNode ? spacing.headingSpacing : node is ParagraphNode ? spacing.paragraphSpacing : 0
        let more: CGFloat = if let gap, isInList { gap == "\n" ? 0 : max(0, own - spacing.listItemSpacing) } else { gap == "\n" ? -own : 0 }
        guard node.getAdditionalBlockLevelAttributes()?.marginBottom ?? 0 != more else { return }
        try node.setAdditionalBlockLevelAttributes(more == 0 ? nil : BlockLevelAttributes(marginBottom: more))
    }

    /// Changes the text of one line and nothing else about it.
    private func fill(_ element: ElementNode, with row: MarkdownRow) throws {
        for child in element.getChildren() { try child.remove() }
        try element.append(Self.nodes(of: row))
    }

    private func fill(_ list: ListNode, with rows: ArraySlice<MarkdownRow>, from old: [Line], isSame: (MarkdownRow, MarkdownRow) -> Bool, _ keys: inout [NodeKey], isFrom: (Int, Int) -> Void) throws {
        let ways = Self.align(old.map(\.row), Array(rows), isSame: isSame, likeness: { Self.likeness($0, $1) })
        let left = Set(ways.compactMap { $0.old })
        var last: Node?
        for (index, (way, row)) in zip(ways, rows).enumerated() {
            let item: ListItemNode
            if let place = way.old, let there: ListItemNode = getNodeByKey(key: old[place].key) {
                item = there
                if !way.isSame { try fill(item, with: row) }
                isFrom(index, place)
            } else {
                item = ListItemNode()
                try item.append(Self.nodes(of: row))
                if let last { _ = try last.insertAfter(nodeToInsert: item) } else if let first = list.getFirstChild() { _ = try first.insertBefore(nodeToInsert: item) } else { try list.append([item]) }
            }
            keys.append(item.key)
            last = item
        }
        for (index, line) in old.enumerated() where !left.contains(index) { try (getNodeByKey(key: line.key) as Node?)?.remove() }
        if let start = rows.first.flatMap(Self.number) { _ = try list.setStart(start) }
        try updateChildrenListItemValue(list: list, children: nil)
    }

    private func make(_ rows: ArraySlice<MarkdownRow>, _ keys: inout [NodeKey]) throws -> Node {
        guard let row = rows.first else { throw MarkdownEditorError.editorStateCorrupted }
        let node: ElementNode
        switch row.kind {
        case .bullet, .number:
            let list = ListNode(listType: row.kind == .number ? .number : .bullet, start: Self.number(of: row) ?? 1)
            for row in rows {
                let item = ListItemNode()
                try item.append(Self.nodes(of: row))
                try list.append([item])
                keys.append(item.key)
            }
            try updateChildrenListItemValue(list: list, children: nil)
            return list
        case .paragraph: node = createParagraphNode()
        case .heading(let level): node = createHeadingNode(headingTag: MarkdownBlockType.HeadingLevel(rawValue: level)?.lexicalType ?? .h5)
        case .quote: node = createQuoteNode()
        case .code: node = createCodeNode()
        }
        try node.append(Self.nodes(of: row))
        keys.append(node.key)
        return node
    }

    private static func number(of row: MarkdownRow) -> Int? { row.kind == .number ? Int(row.marker.dropLast(2).trimmingCharacters(in: .whitespaces)) : nil }

    /// Rows that share a node: those of one list.
    private static func blocks(of rows: [MarkdownRow]) -> [Range<Int>] {
        var blocks: [Range<Int>] = []
        for (index, row) in rows.enumerated() {
            if let last = blocks.last, row.kind.isList, rows[last.lowerBound].kind == row.kind { blocks[blocks.count - 1] = last.lowerBound..<index + 1 } else { blocks.append(index..<index + 1) }
        }
        return blocks
    }

    static func nodes(of row: MarkdownRow) -> [Node] {
        // Something for the caret to be in.
        guard !row.text.isEmpty else { return [createTextNode(text: emptyTextCaretAnchor)] }
        var nodes: [Node] = [], link: (url: String, node: LinkNode)?
        for run in row.runs {
            let made: [Node] = run.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().flatMap { index, part -> [Node] in
                var made: [Node] = index > 0 && row.kind == .quote ? [LineBreakNode()] : []
                let part = index > 0 && row.kind != .quote ? "\n" + part : String(part)
                guard !part.isEmpty else { return made }
                let text = createTextNode(text: part)
                var format = TextFormat()
                (format.bold, format.italic) = (run.format.contains(.bold), run.format.contains(.italic))
                (format.strikethrough, format.code) = (run.format.contains(.strikethrough), run.format.contains(.code))
                _ = try? text.setFormat(format: format)
                made.append(text)
                return made
            }
            guard let url = run.url else {
                link = nil
                nodes += made
                continue
            }
            if link?.url != url {
                let node = LinkNode(url: url, key: nil)
                link = (url, node)
                nodes.append(node)
            }
            try? link?.node.append(made)
        }
        return nodes
    }

    private func remember(_ source: MarkdownSource, keys: [NodeKey], old: [Line], from: [Int: Int]) {
        guard keys.count == source.rows.count else { return }
        if let first = keys.first { heads[first] = source.head }
        for (index, key) in keys.enumerated() {
            var row = source.rows[index]
            // The same Markdown, but the text in the nodes may have marks that were typed and left alone.
            if let line = from[index], old[line].row.source == row.source {
                let gap = row.gap
                row = old[line].row
                row.gap = gap
            }
            let next = index + 1 < keys.count ? keys[index + 1] : nil, previous = index > 0 ? keys[index - 1] : nil
            // Most lines of a page are what they were before the edit.
            if let last = origins[key]?.last, last.next == next, last.previous == previous, last.row == row { continue }
            origins[key, default: []].append(Origin(row: row, runs: Self.clean(row.runs), next: next, previous: previous))
        }
    }

    /// The nodes were made by something else, and nothing is known of them.
    func forget() {
        (origins, heads) = ([:], [:])
    }

    /// How much of two lines is the same, in letters at their start and end.
    private static func likeness(_ one: MarkdownRow, _ other: MarkdownRow) -> Int {
        let (one, other) = (one.source.utf16, other.source.utf16), start = zip(one, other).prefix { $0 == $1 }.count
        return start + zip(one.dropFirst(start).reversed(), other.dropFirst(start).reversed()).prefix { $0 == $1 }.count
    }

    /// For each new element, the old one it is or is made of, in order.
    /// - Parameter likeness: How well an old one can become a new one, or nil when it can't.
    private static func align<Element>(
        _ old: [Element], _ new: [Element], isSame: (Element, Element) -> Bool, likeness: (Element, Element) -> Int?
    ) -> [(old: Int?, isSame: Bool)] {
        var ways = [(old: Int?, isSame: Bool)](repeating: (nil, false), count: new.count)
        let start = zip(old, new).prefix { isSame($0, $1) }.count
        let end = zip(old.dropFirst(start).reversed(), new.dropFirst(start).reversed()).prefix { isSame($0, $1) }.count
        for index in 0..<start { ways[index] = (index, true) }
        for index in 0..<end { ways[new.count - 1 - index] = (old.count - 1 - index, true) }
        let (oldMiddle, newMiddle) = (start..<old.count - end, start..<new.count - end)
        // Comparing any more of them takes too long, and then they are made anew.
        if !oldMiddle.isEmpty, !newMiddle.isEmpty, oldMiddle.count + newMiddle.count < 2_000 {
            let changes = new[newMiddle].difference(from: old[oldMiddle], by: isSame)
            var (gone, come) = (Set<Int>(), Set<Int>())
            for change in changes {
                switch change {
                case .remove(let offset, _, _): gone.insert(start + offset)
                case .insert(let offset, _, _): come.insert(start + offset)
                }
            }
            var place = start
            for index in newMiddle where !come.contains(index) {
                while gone.contains(place) { place += 1 }
                ways[index] = (place, true)
                place += 1
            }
        }
        // Between two that stayed, what changed is matched in order, so that the most of it is kept.
        var index = newMiddle.lowerBound, free = start
        while index < newMiddle.upperBound {
            if let old = ways[index].old { (index, free) = (index + 1, old + 1); continue }
            let end = ways[index..<newMiddle.upperBound].firstIndex { $0.old != nil } ?? newMiddle.upperBound
            let limit = end < newMiddle.upperBound ? ways[end].old! : oldMiddle.upperBound
            for (one, other) in match(Array(old[free..<limit]), Array(new[index..<end]), likeness: likeness) { ways[index + other] = (free + one, false) }
            index = end
        }
        return ways
    }

    private static func match<Element>(_ old: [Element], _ new: [Element], likeness: (Element, Element) -> Int?) -> [(Int, Int)] {
        guard !old.isEmpty, !new.isEmpty else { return [] }
        // Comparing any more of them takes too long, and then the first ones are taken.
        guard old.count * new.count <= 400 else { return zip(old.indices, new.indices).filter { likeness(old[$0], new[$1]) != nil }.map { ($0, $1) } }
        let scores = old.map { one in new.map { likeness(one, $0).map { $0 + 1 } } }
        var best = [[Int]](repeating: [Int](repeating: 0, count: new.count + 1), count: old.count + 1)
        for one in old.indices.reversed() {
            for other in new.indices.reversed() {
                best[one][other] = max(best[one + 1][other], best[one][other + 1], scores[one][other].map { $0 + best[one + 1][other + 1] } ?? 0)
            }
        }
        var (one, other, pairs) = (0, 0, [(Int, Int)]())
        while one < old.count, other < new.count {
            if let score = scores[one][other], best[one][other] == score + best[one + 1][other + 1] {
                pairs.append((one, other))
                (one, other) = (one + 1, other + 1)
            } else if best[one][other] == best[one + 1][other] { one += 1 } else { other += 1 }
        }
        return pairs
    }
}
#endif
