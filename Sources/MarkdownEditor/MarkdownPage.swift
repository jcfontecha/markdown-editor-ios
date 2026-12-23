/*
 * MarkdownPage
 *
 * What a return, a backspace, a paste, a button and typed marks do to a page of rows, with nothing of Lexical in it. Rows that
 * aren't touched stay as they are, to the letter.
 */

import Foundation

struct MarkdownPage {
    /// A place in the text of a row, without its marks. In UTF-16.
    struct Spot: Comparable {
        var row, offset: Int
        static func < (one: Spot, other: Spot) -> Bool { (one.row, one.offset) < (other.row, other.offset) }
    }

    var rows: [MarkdownRow]
    var anchor, focus: Spot
    let syntax: MarkdownSyntax

    var start: Spot { min(anchor, focus) }
    var end: Spot { max(anchor, focus) }
    var isCollapsed: Bool { anchor == focus }

    /// The look of the words around the caret. Nil in an empty line, where any can be typed.
    var look: InlineFormatting? {
        var left = start.offset
        for run in rows[start.row].runs {
            left -= run.text.utf16.count
            if left <= 0 { return run.format }
        }
        return rows[start.row].runs.last?.format
    }

    private mutating func put(_ row: Int, _ offset: Int) {
        anchor = Spot(row: row, offset: min(offset, rows[row].text.utf16.count))
        focus = anchor
    }

    // MARK: - Lines

    /// Splits the line at the caret. A list goes on, until a return in an empty item of it; after a heading comes a paragraph.
    /// - Parameter isClose: Without a blank line between the two.
    mutating func breakLine(isClose: Bool = false) -> Bool {
        let first = rows[start.row], last = rows[end.row]
        guard ![first, last].contains(where: { $0.kind == .code || $0.kind == .quote }) else { return false }
        let before = Self.split(first, at: start.offset).before, after = Self.split(last, at: end.offset).after
        if first.kind.isList, isCollapsed, first.text.isEmpty {
            change(start.row..<start.row + 1, to: [written(.paragraph, [])])
        } else if case .heading = first.kind, isCollapsed, before.isEmpty, !after.isEmpty {
            // The heading goes down.
            change(start.row..<start.row, to: [written(.paragraph, [])])
            put(start.row + 1, 0)
            return true
        } else {
            var top = after.isEmpty && isCollapsed ? first : written(first.kind, before, marker: first.marker)
            let isSame = first.kind.isList
            let bottom = written(isSame ? first.kind : .paragraph, after, marker: isSame ? first.kind == .number ? Self.next(first.marker) : first.marker : "")
            top.gap = isClose ? "\n" : ""
            change(start.row..<end.row + 1, to: [top, bottom])
            put(start.row + 1, 0)
            return true
        }
        put(start.row, 0)
        return true
    }

    /// A backspace at the start of a line: a heading or a list item is a paragraph again, and that goes on in the line before.
    mutating func joinBack() -> Bool {
        guard isCollapsed, start.offset == 0 else { return false }
        let index = start.row, row = rows[index]
        switch row.kind {
        case .code, .quote: return false
        case .heading, .bullet, .number:
            change(index..<index + 1, to: [written(.paragraph, row.runs)])
        case .paragraph:
            guard index > 0 else { return true }
            let above = rows[index - 1], length = above.text.utf16.count
            guard above.kind != .code, above.kind != .quote else { return false }
            if above.source.isEmpty {
                change(index - 1..<index, to: [])
            } else {
                change(index - 1..<index + 1, to: [row.text.isEmpty ? above : written(above.kind, above.runs + row.runs, marker: above.marker)])
            }
            put(index - 1, length)
        }
        return true
    }

    /// Takes out what is selected, when that is more than text of one line.
    mutating func removeRows() -> Bool {
        guard start.row != end.row else { return false }
        let place = start, first = rows[place.row]
        change(place.row..<end.row + 1, to: [written(first.kind, Self.split(first, at: place.offset).before + Self.split(rows[end.row], at: end.offset).after, marker: first.marker)])
        put(place.row, place.offset)
        return true
    }

    /// Makes the selected lines what is asked for, or paragraphs when all of them are that.
    mutating func set(_ kind: MarkdownRow.Kind) -> Bool {
        // A selection that ends in front of a line has nothing of it.
        let last = end.offset == 0 && end.row > start.row ? end.row - 1 : end.row
        let hasWords = rows[start.row...last].contains { !$0.source.isEmpty }
        let chosen = (start.row...last).filter { !hasWords || !rows[$0].source.isEmpty }
        guard ![kind == .code, kind == .quote].contains(true), !chosen.contains(where: { rows[$0].kind == .code || rows[$0].kind == .quote }) else { return false }
        let isOn = chosen.allSatisfy { rows[$0].kind == kind }
        for index in chosen where isOn || rows[index].kind != kind {
            change(index..<index + 1, to: [written(isOn ? .paragraph : kind, rows[index].runs, marker: isOn ? "" : marker(kind, at: index))])
        }
        return true
    }

    private func marker(_ kind: MarkdownRow.Kind, at index: Int) -> String {
        let above = index > 0 && rows[index - 1].kind == kind ? rows[index - 1].marker : nil
        switch kind {
        case .bullet: return above ?? (index + 1 < rows.count && rows[index + 1].kind == kind ? rows[index + 1].marker : "- ")
        case .number: return above.map(Self.next) ?? "1. "
        case .heading(let level): return String(repeating: "#", count: level) + " "
        case .paragraph, .quote, .code: return ""
        }
    }

    // MARK: - Typed marks

    /// After a space: what stands in front of the caret may make the line a heading or a list item.
    mutating func readMarker() -> Bool {
        let row = rows[start.row]
        guard isCollapsed, row.kind == .paragraph else { return false }
        let read = MarkdownSource.row(row.source, syntax: syntax)
        guard read.kind != .paragraph, read.marker.utf16.count == start.offset, row.source.utf16.prefix(start.offset).elementsEqual(read.marker.utf16) else { return false }
        change(start.row..<start.row + 1, to: [read])
        put(start.row, 0)
        return true
    }

    /// After a mark: it may be the second of a pair.
    mutating func readMarks() -> Bool {
        let row = rows[start.row], offset = start.offset
        guard isCollapsed, offset > 0, row.kind != .code, row.kind != .quote else { return false }
        let read = MarkdownSource.row(row.source, syntax: syntax)
        guard read.kind == row.kind, read.marker == row.marker, MarkdownRun.merged(read.runs) != MarkdownRun.merged(row.runs),
              let place = Self.places(row.runs).dropFirst(offset - 1).first else { return false }
        let left = Self.places(read.runs), mark = Array(row.source.utf16)[place]
        // It is a mark now, and no other of its kind is left beside the words: `**bold*` waits for its last star.
        guard !left.contains(place) else { return false }
        for (index, run) in read.runs.enumerated() where !run.format.isEmpty {
            if index > 0, read.runs[index - 1].format.isEmpty, read.runs[index - 1].text.utf16.last == mark { return false }
            if index + 1 < read.runs.count, read.runs[index + 1].format.isEmpty, read.runs[index + 1].text.utf16.first == mark { return false }
        }
        rows[start.row].runs = read.runs
        put(start.row, left.prefix { $0 < place }.count)
        return true
    }

    /// Where each unit of these runs is in the Markdown they were read from.
    private static func places(_ runs: [MarkdownRun]) -> [Int] { runs.flatMap { $0.place..<$0.place + $0.text.utf16.count } }

    // MARK: - Copy and paste

    /// Puts text in place of what is selected. What it says in Markdown it is.
    mutating func paste(_ text: String) {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var pasted = MarkdownSource(text, syntax: syntax).rows
        let row = rows[start.row], before = Self.split(row, at: start.offset).before, after = Self.split(rows[end.row], at: end.offset).after
        let endsLine = pasted.last?.gap.isEmpty == false
        guard row.kind != .code else {
            change(start.row..<end.row + 1, to: [written(.code, before + [MarkdownRun(text: text)] + after, marker: row.marker)])
            return put(start.row, (before.map(\.text).joined() + text).utf16.count)
        }
        if pasted.count == 1, !endsLine, !before.isEmpty || pasted[0].kind == .paragraph {
            // In the line there is. A marker in the middle of it is text.
            let runs = pasted[0].kind == .paragraph || pasted[0].kind == .code ? pasted[0].runs : MarkdownSource.runs(text, syntax: syntax)
            change(start.row..<end.row + 1, to: [written(row.kind, before + runs + after, marker: row.marker)])
            return put(start.row, (before + runs).reduce(0) { $0 + $1.text.utf16.count })
        }
        let first = start.row, count = pasted.count
        var caret = Spot(row: first + count - 1, offset: pasted[count - 1].text.utf16.count)
        if !before.isEmpty || row.kind != .paragraph && pasted[0].kind == .paragraph {
            if pasted[0].kind == .paragraph {
                if count == 1 { caret.offset += before.reduce(0) { $0 + $1.text.utf16.count } }
                let gap = pasted[0].gap
                pasted[0] = written(row.kind, before + pasted[0].runs, marker: row.marker)
                pasted[0].gap = gap
            } else {
                let top = written(row.kind, before, marker: row.marker)
                pasted.insert(top, at: 0)
                caret.row += 1
            }
        }
        if !after.isEmpty {
            let last = pasted.count - 1
            if endsLine || pasted[last].kind == .code {
                let isSame = pasted[last].kind.isList && pasted[last].kind == rows[end.row].kind
                pasted.append(written(isSame ? rows[end.row].kind : .paragraph, after, marker: isSame ? rows[end.row].marker : ""))
                if pasted[last].kind != .paragraph { pasted[last].gap = "" }
            } else {
                pasted[last] = written(pasted[last].kind, pasted[last].runs + after, marker: pasted[last].marker)
            }
        }
        change(first..<end.row + 1, to: pasted, counts: false)
        put(caret.row, caret.offset)
    }

    /// What is selected, in Markdown and in words alone.
    var selected: (markdown: String, words: String) {
        var markdown = "", words = ""
        for index in start.row...end.row {
            let row = rows[index]
            var part = row
            let isWhole = (index > start.row || start.offset == 0) && (index < end.row || end.offset == row.text.utf16.count && start.row < end.row)
            if !isWhole {
                var runs = row.runs
                if index == end.row { runs = Self.split(row, at: end.offset).before }
                if index == start.row { runs = Self.split(MarkdownRow(runs: runs), at: start.offset).after }
                // The words of a part of a line, and not that it was a heading.
                part = index == start.row ? written(.paragraph, runs) : written(row.kind, runs, marker: row.marker)
            }
            let gap = index < end.row ? row.gap : ""
            markdown += part.source + gap
            words += (part.kind.isList ? part.marker : "") + part.text + gap
        }
        return (markdown, words)
    }

    // MARK: - Rows

    private func written(_ kind: MarkdownRow.Kind, _ runs: [MarkdownRun], marker: String = "") -> MarkdownRow {
        MarkdownSource.written(kind, marker: marker, runs: runs, syntax: syntax)
    }

    /// Puts rows in place of others. The last of them gets the line breaks of the last one there was, and what is around them
    /// keeps its own for as long as they still say the same.
    private mutating func change(_ range: Range<Int>, to new: [MarkdownRow], counts: Bool = true) {
        func isOneList(_ index: Int) -> Bool { index >= 0 && index + 1 < rows.count && rows[index].kind.isList && rows[index].kind == rows[index + 1].kind }
        let first = range.lowerBound, end = first + new.count, last = range.isEmpty ? nil : rows[range.upperBound - 1].gap
        let wasOneList = [first - 1: isOneList(first - 1)].merging(new.isEmpty ? [:] : [end - 1: isOneList(range.upperBound - 1)]) { one, _ in one }
        // Text that starts with a marker is what the marker says, as it will be when the page is read again.
        rows.replaceSubrange(range, with: new.map { row in
            let read = row.kind == .paragraph ? MarkdownSource.row(row.source, syntax: syntax) : row
            return read.kind == .paragraph ? row : read
        })
        if !new.isEmpty { rows[end - 1].gap = last ?? "" }
        for index in max(0, first - 1)..<max(end, first) {
            guard index + 1 < rows.count else {
                rows[index].gap = rows[index].source.isEmpty ? "" : last ?? ""
                break
            }
            let isNew = wasOneList[index].map { $0 != isOneList(index) } ?? false
            rows[index].gap = MarkdownSource.gap(after: rows[index], before: rows[index + 1], like: isNew ? "" : rows[index].gap)
        }
        guard counts else { return }
        // The numbers of a list go on from the first one that changed.
        for index in max(1, first)..<max(1, rows.count) {
            guard rows[index].kind == .number, rows[index - 1].kind == .number else { break }
            let marker = Self.next(rows[index - 1].marker), gap = rows[index].gap
            if rows[index].marker == marker {
                if index >= end { break }
                continue
            }
            rows[index] = written(.number, rows[index].runs, marker: marker)
            rows[index].gap = gap
        }
    }

    private static func next(_ marker: String) -> String {
        let indent = marker.prefix { $0 == " " || $0 == "\t" }
        return "\(indent)\((Int(marker.dropFirst(indent.count).dropLast(2)) ?? 0) + 1). "
    }

    /// A row's text up to a place in it, and from there on.
    static func split(_ row: MarkdownRow, at offset: Int) -> (before: [MarkdownRun], after: [MarkdownRun]) {
        var left = offset, before: [MarkdownRun] = [], after: [MarkdownRun] = []
        for run in row.runs {
            let units = Array(run.text.utf16), cut = min(left, units.count)
            var (head, tail) = (run, run)
            head.text = String(decoding: units[..<cut], as: UTF16.self)
            tail.text = String(decoding: units[cut...], as: UTF16.self)
            if !head.text.isEmpty { before.append(head) }
            if !tail.text.isEmpty { after.append(tail) }
            left -= cut
        }
        return (before, after)
    }
}

extension MarkdownSource {
    init(head: String, rows: [MarkdownRow]) { (self.head, self.rows) = (head, rows) }

    /// The line breaks between two rows, so that they are read back as these two and nothing between them.
    /// - Parameter now: What is there, if anything.
    static func gap(after row: MarkdownRow, before next: MarkdownRow, like now: String) -> String {
        if row.source.isEmpty || next.source.isEmpty { return "\n\n" }
        return !now.isEmpty ? now : row.kind.isList && row.kind == next.kind ? "\n" : "\n\n"
    }
}
