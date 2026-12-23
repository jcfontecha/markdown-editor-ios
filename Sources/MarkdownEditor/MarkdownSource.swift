/*
 * MarkdownSource
 *
 * Markdown read and written line by line, so that it comes back exactly as it was. Used when
 * `EditorBehavior.sourceFormatting` is `.preserved`; it knows nothing of Lexical.
 *
 * - Every line is a block of its own: a paragraph, a heading, a list item. Only quotes and fenced code go over several.
 * - Each row keeps the text it was read from and the line breaks after it. `MarkdownSourceMap` writes both back for as long as
 *   the row is what it was.
 * - Syntax that isn't switched on stays what it is: text.
 * - Text is never escaped. What is typed is what is written.
 *
 * Places are in UTF-16, as those of a text view.
 */

import Foundation

/// What of Markdown means something.
struct MarkdownSyntax: Equatable {
    var headings, bullets, numbers, emphasis, inlineCode, links, quotes, codeBlocks: Bool

    init(_ features: MarkdownFeatureSet) {
        headings = features.contains(.headers)
        bullets = !features.isDisjoint(with: [.lists, .bulletLists])
        numbers = features.contains(.lists)
        emphasis = !features.isDisjoint(with: [.inlineFormatting, .emphasis])
        inlineCode = features.contains(.inlineFormatting)
        links = features.contains(.links)
        quotes = features.contains(.quotes)
        codeBlocks = features.contains(.codeBlocks)
    }
}

/// Text of one look.
struct MarkdownRun: Equatable {
    var text: String
    var format: InlineFormatting = []
    var url: String?
    /// Where its text starts in the row it was read from or written to.
    var place = 0

    func looksLike(_ other: MarkdownRun) -> Bool { format == other.format && url == other.url }

    /// As few runs as there are looks. Places are lost.
    static func merged(_ runs: [MarkdownRun]) -> [MarkdownRun] {
        var merged: [MarkdownRun] = []
        for var run in runs where !run.text.isEmpty {
            run.place = 0
            if let last = merged.last, last.looksLike(run) { merged[merged.count - 1].text += run.text } else { merged.append(run) }
        }
        return merged
    }
}

/// One block of a document, with the Markdown it is written as.
struct MarkdownRow: Equatable {
    enum Kind: Equatable {
        case paragraph, heading(Int), bullet, number, quote, code
        var isList: Bool { self == .bullet || self == .number }
    }

    var kind = Kind.paragraph
    /// What stands in front of its text: `## `, `- `, `  * `, `3. `.
    var marker = ""
    var runs: [MarkdownRun] = []
    /// All of its Markdown, without the line breaks after it.
    var source = ""
    /// The line breaks after it.
    var gap = ""

    var text: String { runs.map(\.text).joined() }
}

struct MarkdownSource: Equatable {
    /// Line breaks that are no blank line of their own, in front of the first row.
    var head = ""
    /// At least one. Blank lines the writer left open are rows without text.
    var rows: [MarkdownRow] = []

    var markdown: String { rows.reduce(into: head) { $0 += $1.source + $1.gap } }
    var plainText: String { rows.reduce(into: head) { $0 += $1.text + $1.gap } }

    // MARK: - Reading

    init(_ markdown: String, syntax: MarkdownSyntax) {
        let lines = Array(markdown.utf16).split(separator: 0x0A, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF16.self) }
        var index = 0
        func breaks(_ count: Int) -> String { String(repeating: "\n", count: count) }

        /// The rows that a run of blank lines is, and what is left over. Between two rows of text is one blank line; every two
        /// line breaks more are an empty row.
        func open(_ count: Int, isBetween: Bool) -> (rows: Int, rest: Int) {
            let rows = isBetween ? max(0, (count - 2) / 2) : count / 2
            return (rows, count - 2 * (isBetween ? rows + 1 : rows))
        }

        while index < lines.count {
            let first = index
            while index < lines.count, lines[index].isEmpty { index += 1 }
            let blank = index - first, isEnd = index == lines.count
            // The line break that ends the row before is one of them.
            let count = rows.isEmpty ? (isEnd ? blank - 1 : blank) : (isEnd ? blank : blank + 1)
            if rows.isEmpty {
                let (empty, rest) = open(count, isBetween: false)
                head = breaks(rest)
                rows += Array(repeating: MarkdownRow(gap: breaks(2)), count: empty)
                if isEnd { rows.append(MarkdownRow()) }
            } else if isEnd {
                let (empty, rest) = open(count, isBetween: false)
                if empty > 0 {
                    rows[rows.count - 1].gap = breaks(2)
                    rows += Array(repeating: MarkdownRow(gap: breaks(2)), count: empty)
                    rows[rows.count - 1].gap = ""
                }
                rows[rows.count - 1].gap += breaks(rest)
            } else if count > 0 {
                let (empty, rest) = open(count, isBetween: true)
                if empty > 0 {
                    rows[rows.count - 1].gap = breaks(2)
                    rows += Array(repeating: MarkdownRow(gap: breaks(2)), count: empty)
                    rows[rows.count - 1].gap += breaks(rest)
                } else {
                    rows[rows.count - 1].gap = breaks(count)
                }
            }
            guard !isEnd else { break }
            rows.append(Self.row(lines, &index, syntax))
        }
    }

    private static func row(_ lines: [String], _ index: inout Int, _ syntax: MarkdownSyntax) -> MarkdownRow {
        if syntax.codeBlocks, let row = code(lines, &index) { return row }
        if syntax.quotes, let row = quote(lines, &index, syntax) { return row }
        defer { index += 1 }
        return row(lines[index], syntax: syntax)
    }

    /// One line of Markdown: anything but a quote or code.
    static func row(_ line: String, syntax: MarkdownSyntax) -> MarkdownRow {
        let (kind, marker) = marker(of: line, syntax: syntax)
        let text = String(line.utf16.dropFirst(marker.utf16.count)) ?? ""
        return MarkdownRow(kind: kind, marker: marker, runs: runs(text, at: marker.utf16.count, syntax: syntax), source: line)
    }

    private static func marker(of line: String, syntax: MarkdownSyntax) -> (MarkdownRow.Kind, String) {
        if syntax.headings {
            let level = line.prefix { $0 == "#" }.count
            if (1...6).contains(level), line.dropFirst(level).first == " " { return (.heading(level), String(line.prefix(level + 1))) }
        }
        let indent = line.prefix { $0 == " " || $0 == "\t" }, rest = line.dropFirst(indent.count)
        if syntax.bullets, let mark = rest.first, "-*+".contains(mark), rest.dropFirst().first == " " { return (.bullet, indent + String(rest.prefix(2))) }
        if syntax.numbers {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            if (1...9).contains(digits.count), rest.dropFirst(digits.count).hasPrefix(". ") { return (.number, String(indent + digits) + ". ") }
        }
        return (.paragraph, "")
    }

    private static func quote(_ lines: [String], _ index: inout Int, _ syntax: MarkdownSyntax) -> MarkdownRow? {
        guard lines[index].hasPrefix("> ") else { return nil }
        var row = MarkdownRow(kind: .quote, marker: "> "), all: [String] = []
        while index < lines.count, lines[index].hasPrefix("> ") {
            let place = all.reduce(0) { $0 + $1.utf16.count + 1 }
            if !all.isEmpty { row.runs.append(MarkdownRun(text: "\n", place: place - 1)) }
            row.runs += runs(String(lines[index].dropFirst(2)), at: place + 2, syntax: syntax)
            all.append(lines[index])
            index += 1
        }
        row.source = all.joined(separator: "\n")
        return row
    }

    private static func code(_ lines: [String], _ index: inout Int) -> MarkdownRow? {
        guard let fence = ["```", "~~~"].first(where: { lines[index].hasPrefix($0) }),
              let end = lines[(index + 1)...].firstIndex(where: { $0.hasPrefix(fence) }) else { return nil }
        let text = lines[(index + 1)..<end].joined(separator: "\n"), marker = lines[index] + "\n"
        let row = MarkdownRow(
            kind: .code, marker: marker, runs: text.isEmpty ? [] : [MarkdownRun(text: text, place: marker.utf16.count)],
            source: lines[index...end].joined(separator: "\n"))
        index = end + 1
        return row
    }

    // MARK: - Text in a line

    static func runs(_ text: String, at start: Int = 0, syntax: MarkdownSyntax) -> [MarkdownRun] {
        guard !text.isEmpty else { return [] }
        let units = Array(text.utf16)
        var isMark = [Bool](repeating: false, count: units.count)
        var formats = [InlineFormatting](repeating: [], count: units.count)
        var urls = [String?](repeating: nil, count: units.count)
        // Code is read first: nothing in it means anything.
        var isTaken = isMark
        if syntax.inlineCode {
            var place = 0
            while let open = units[place...].firstIndex(of: Unit.backtick), let close = units[(open + 1)...].firstIndex(of: Unit.backtick) {
                if close > open + 1 {
                    for at in open...close { isTaken[at] = true; formats[at] = .code }
                    (isMark[open], isMark[close]) = (true, true)
                }
                place = close > open + 1 ? close + 1 : close
                if place >= units.count { break }
            }
        }
        if syntax.links { Self.links(units, &isMark, &isTaken, &urls) }
        if syntax.emphasis { emphasis(units, hasStrikes: syntax.inlineCode, &isMark, isTaken, &formats) }

        var runs: [MarkdownRun] = [], from: Int?
        for at in 0...units.count {
            let goesOn = at < units.count && !isMark[at]
            if let start_ = from, !goesOn || formats[at] != formats[start_] || urls[at] != urls[start_] {
                runs.append(MarkdownRun(text: String(decoding: units[start_..<at], as: UTF16.self), format: formats[start_], url: urls[start_], place: start + start_))
                from = nil
            }
            if goesOn, from == nil { from = at }
        }
        return runs
    }

    private enum Unit {
        static let backtick: UInt16 = 0x60, star: UInt16 = 0x2A, line: UInt16 = 0x5F, wave: UInt16 = 0x7E, backslash: UInt16 = 0x5C, at: UInt16 = 0x40
        static func isSpace(_ unit: UInt16) -> Bool { Unicode.Scalar(unit)?.properties.isWhitespace == true }
        static func isDigit(_ unit: UInt16) -> Bool { (0x30...0x39).contains(unit) }
        static func isWord(_ unit: UInt16) -> Bool { Unicode.Scalar(unit).map(CharacterSet.alphanumerics.contains) ?? false }
    }

    private static func links(_ units: [UInt16], _ isMark: inout [Bool], _ isTaken: inout [Bool], _ urls: inout [String?]) {
        var place = 0
        while let open = units[place...].firstIndex(of: 0x5B) {
            place = open + 1
            guard !isTaken[open], let close = units[place...].firstIndex(of: 0x5D), close > open + 1, close + 1 < units.count, units[close + 1] == 0x28,
                  let end = units[(close + 2)...].firstIndex(of: 0x29) else { continue }
            let url = String(decoding: units[(close + 2)..<end], as: UTF16.self)
            for at in open...end { urls[at] = url }
            for at in [open] + Array(close...end) { (isMark[at], isTaken[at]) = (true, true) }
            place = end + 1
        }
    }

    /// Stars, underscores and, in twos, tildes around words. As in CommonMark a mark touches the words it is around, and pairs lie
    /// inside each other. What people type or paste without meaning a mark stays: one between spaces or numbers, those inside of a
    /// word or a name (`snake_case`, `@_name_`), after a backslash and in an address.
    private static func emphasis(_ units: [UInt16], hasStrikes: Bool, _ isMark: inout [Bool], _ isTaken: [Bool], _ formats: inout [InlineFormatting]) {
        struct Marks { let unit: UInt16, start, count: Int; var left: Range<Int>; let opens, closes: Bool }
        let addresses = Self.addresses(units)
        var open: [Marks] = [], at = 0
        while at < units.count {
            let unit = units[at], start = at
            guard [Unit.star, Unit.line, Unit.wave].contains(unit), !isTaken[at] else { at += 1; continue }
            while at < units.count, units[at] == unit, !isTaken[at] { at += 1 }
            let before = start > 0 ? units[start - 1] : nil, after = at < units.count ? units[at] : nil
            if unit == Unit.wave, !hasStrikes || at - start != 2 { continue }
            if before == Unit.backslash || addresses.contains(where: { $0.contains(start) }) { continue }
            if unit == Unit.star, let before, let after, Unit.isDigit(before), Unit.isDigit(after) { continue }
            var opens = after.map { !Unit.isSpace($0) } ?? false, closes = before.map { !Unit.isSpace($0) } ?? false
            if unit == Unit.line {
                opens = opens && before.map { !Unit.isWord($0) && $0 != Unit.at } ?? true
                closes = closes && after.map { !Unit.isWord($0) } ?? true
                // Two of them are far more often part of a name than bold.
                if at - start > 1 { continue }
            }
            var marks = Marks(unit: unit, start: start, count: at - start, left: start..<at, opens: opens, closes: closes)
            while closes, !marks.left.isEmpty {
                guard let index = open.lastIndex(where: { other in
                    guard other.unit == unit else { return false }
                    return !((other.closes || opens) && (other.count + marks.count) % 3 == 0 && (other.count % 3 != 0 || marks.count % 3 != 0))
                }) else { break }
                let used = min(2, open[index].left.count, marks.left.count)
                let from = open[index].left.upperBound - used, to = marks.left.lowerBound + used
                for place in from..<from + used { isMark[place] = true }
                for place in to - used..<to { isMark[place] = true }
                for place in from + used..<to - used { formats[place].insert(unit == Unit.wave ? .strikethrough : used == 2 ? .bold : .italic) }
                open.removeSubrange((index + 1)...)
                open[index].left = open[index].left.lowerBound..<from
                if open[index].left.isEmpty { open.remove(at: index) }
                marks.left = to..<marks.left.upperBound
            }
            if opens, !marks.left.isEmpty { open.append(marks) }
        }
    }

    /// From the scheme of each web address to its end, without marks around it.
    private static func addresses(_ units: [UInt16]) -> [Range<Int>] {
        var found: [Range<Int>] = [], place = 0
        while place + 2 < units.count, let colon = units[place...].firstIndex(of: 0x3A) {
            place = colon + 1
            guard units[place...].starts(with: [0x2F, 0x2F]) else { continue }
            var end = units[place...].firstIndex(where: Unit.isSpace) ?? units.count
            place = end
            while end > colon, units[end - 1] == Unit.star || units[end - 1] == Unit.line { end -= 1 }
            found.append(colon..<end)
        }
        return found
    }
}

// MARK: - Writing

extension MarkdownSource {
    /// The Markdown of a row, with the place each of its runs has in it.
    static func written(_ kind: MarkdownRow.Kind, marker: String, runs: [MarkdownRun], syntax: MarkdownSyntax) -> MarkdownRow {
        let runs = MarkdownRun.merged(runs)
        switch kind {
        case .code:
            let text = runs.map(\.text).joined(), start = marker.isEmpty ? "```\n" : marker, fence = String(start.prefix(3))
            return MarkdownRow(
                kind: kind, marker: start, runs: text.isEmpty ? [] : [MarkdownRun(text: text, place: start.utf16.count)], source: start + text + "\n" + fence)
        case .quote:
            var row = MarkdownRow(kind: kind, marker: "> ", source: "> "), line: [MarkdownRun] = []
            func end() {
                let written = Self.line(line, at: row.source.utf16.count, syntax: syntax)
                row.runs += written.runs
                row.source += written.text
                line = []
            }
            for run in runs {
                for (index, part) in run.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    if index > 0 {
                        end()
                        row.runs.append(MarkdownRun(text: "\n", place: row.source.utf16.count))
                        row.source += "\n> "
                    }
                    var piece = run
                    piece.text = String(part)
                    if !part.isEmpty { line.append(piece) }
                }
            }
            end()
            return row
        default:
            let written = line(runs, at: marker.utf16.count, syntax: syntax)
            return MarkdownRow(kind: kind, marker: marker, runs: written.runs, source: marker + written.text)
        }
    }

    /// Text with marks that read back as what it is. When there are none for it, as for italics from the middle of bold words
    /// into the ones after, a look is left out rather than a mark shown.
    private static func line(_ runs: [MarkdownRun], at start: Int, syntax: MarkdownSyntax) -> (runs: [MarkdownRun], text: String) {
        guard runs.contains(where: { !$0.format.isEmpty || $0.url != nil }) else {
            var place = start
            return (runs.map { run in
                defer { place += run.text.utf16.count }
                return MarkdownRun(text: run.text, place: place)
            }, runs.map(\.text).joined())
        }
        // Looks that cross each other are closed and opened again between two runs, where there may be a space.
        let trimmed = trimmed(runs), apart = MarkdownRun.merged(trimmed.flatMap { self.trimmed([$0]) })
        let looks: [InlineFormatting] = [.strikethrough, .italic, [.italic, .strikethrough], .bold, [.bold, .italic, .strikethrough]]
        for kept in [trimmed, apart] + looks.map({ look in
            MarkdownRun.merged(trimmed.map { run in
                var run = run
                run.format.subtract(look)
                return run
            })
        }) {
            let written = marked(kept, at: start)
            if MarkdownRun.merged(Self.runs(written.text, syntax: syntax)) == kept { return written }
        }
        return marked(trimmed, at: start)
    }

    /// Marks touch words, so the spaces at the ends of a look aren't part of it.
    private static func trimmed(_ runs: [MarkdownRun]) -> [MarkdownRun] {
        var pieces: [(text: Character, format: InlineFormatting, url: String?)] = runs.flatMap { run in run.text.map { ($0, run.format, run.url) } }
        for format in [InlineFormatting.bold, .italic, .strikethrough] {
            var from = 0
            while let start = pieces[from...].firstIndex(where: { $0.format.contains(format) }) {
                let end = pieces[start...].firstIndex { !$0.format.contains(format) } ?? pieces.count
                var (first, last) = (start, end)
                while first < last, pieces[first].text.isWhitespace { pieces[first].format.remove(format); first += 1 }
                while last > first, pieces[last - 1].text.isWhitespace { pieces[last - 1].format.remove(format); last -= 1 }
                from = end
            }
        }
        return MarkdownRun.merged(pieces.map { MarkdownRun(text: String($0.text), format: $0.format, url: $0.url) })
    }

    private static func marked(_ runs: [MarkdownRun], at start: Int) -> (runs: [MarkdownRun], text: String) {
        let marks: [(InlineFormatting, String)] = [(.bold, "**"), (.italic, "*"), (.strikethrough, "~~")]
        var text = "", placed: [MarkdownRun] = [], open: [(format: InlineFormatting, mark: String)] = [], url: String?
        func close(to count: Int) { while open.count > count { text += open.removeLast().mark } }
        for (index, run) in runs.enumerated() {
            if url != nil, run.url != url {
                close(to: 0)
                text += "](\(url!))"
            }
            if let first = open.firstIndex(where: { !run.format.contains($0.format) }) { close(to: first) }
            if let new = run.url, new != url {
                close(to: 0)
                text += "["
            }
            url = run.url
            /// How far a look goes on from here.
            func reach(_ format: InlineFormatting) -> Int { runs[index...].prefix { $0.format.contains(format) && $0.url == run.url }.count }
            let new = marks.filter { mark in run.format.contains(mark.0) && !open.contains { $0.format == mark.0 } }
            for (format, mark) in new.sorted(by: { reach($0.0) > reach($1.0) }) {
                text += mark
                open.append((format, mark))
            }
            let code = run.format.contains(.code) ? "`" : ""
            text += code
            var run = run
            run.place = start + text.utf16.count
            placed.append(run)
            text += run.text + code
        }
        close(to: 0)
        if let url { text += "](\(url))" }
        return (placed, text)
    }
}
