import NamusSyntax

/// PrintItem (spec 6.5): a run of tokens on one line, or broken at its breakable lists, one after another.
extension Printer {
    /// The tokens from `first` through `last` printed by PrintItem at `indent`: on one line if nothing must break
    /// and it fits, else broken at its first breakable list, again and again. `excluding` is a clause list whose
    /// first line is being printed, and `ignoringWidth` keeps lines that are too wide unbroken.
    func run(_ first: Int, _ last: Int, indent: Int, excluding: Int? = nil, ignoringWidth: Bool = false)
        throws(Misplaced) -> [Line] {
        var lines: [Line] = []
        var start = first
        while true {
            let breaks = hasMustBreak(start, last, excluding: excluding)
            if !breaks, ignoringWidth || fits(start, last, indent: indent) {
                return lines + (try flat(start, last, indent: indent))
            }
            guard let list = firstBreakableList(start, last, excluding: excluding) else {
                return lines + (try flat(start, last, indent: indent))
            }
            if list.shape == .clause {
                return lines + (try clauseLines(list, from: start, through: last, indent: indent))
            }
            lines += try flat(start, list.opening, indent: indent)
            lines += try elementLines(of: list, indent: indent + 2)
            start = list.end
        }
    }

    /// A broken bracket list's elements, each on its own lines at `indent` after its leading comments and followed
    /// by `,`, then its dangling comments (6.5 step 6).
    private func elementLines(of list: ItemList, indent: Int) throws(Misplaced) -> [Line] {
        var lines: [Line] = []
        for element in list.items {
            lines += commentLines(comments.leading[element] ?? [], indent: indent, keepingBlankLines: false)
            let content = tree.content(element)
            var element = try run(content.lowerBound, content.upperBound, indent: indent)
            element[element.count - 1].text += ","
            lines += element
        }
        return lines + commentLines(comments.dangling[list.id] ?? [], indent: indent, keepingBlankLines: false)
    }

    /// A broken clause list (6.5 step 7): the text up to the end of its first element, which never moves, then each
    /// later element on its own lines one level deeper, with `,` after each but the last. What follows the list, an
    /// arm's `=>`, stays on the last element's line.
    private func clauseLines(_ list: ItemList, from start: Int, through last: Int, indent: Int)
        throws(Misplaced) -> [Line] {
        let firstEnd = tree.content(list.items[0]).upperBound
        var lines = try run(start, firstEnd, indent: indent, excluding: list.id, ignoringWidth: true)
        for element in list.items.dropFirst() {
            lines[lines.count - 1].text += ","
            lines += commentLines(comments.leading[element] ?? [], indent: indent + 2, keepingBlankLines: false)
            let content = tree.content(element)
            lines += try run(content.lowerBound, content.upperBound, indent: indent + 2)
        }
        guard texts.printed(from: list.end + 1) <= last else { return lines }
        let rest = try flat(list.end + 1, last, indent: lines[lines.count - 1].indent)
        let joined = lines[lines.count - 1].text + (texts.spaceBefore[texts.printed(from: list.end + 1)] ? " " : "")
        lines[lines.count - 1].text = joined + rest[0].text
        lines[lines.count - 1].comment = rest[0].comment ?? lines[lines.count - 1].comment
        return lines + rest.dropFirst()
    }

    /// The tokens from `first` through `last` on one line at `indent`, spaced as 6.4 says. A block string's value
    /// follows on lines of its own, one level deeper than the line its `"""` opens on, and its closing `"""` starts
    /// a line at that depth that holds the rest. A trailing comment ends the line of the token it trails.
    func flat(_ first: Int, _ last: Int, indent: Int) throws(Misplaced) -> [Line] {
        var lines = [Line(indent: indent, text: "")]
        var index = texts.printed(from: first)
        while index <= last {
            let current = lines.count - 1
            if !lines[current].text.isEmpty, texts.spaceBefore[index] { lines[current].text += " " }
            lines[current].text += texts.texts[index]
            if let value = texts.blockLines[index] {
                let depth = lines[current].indent + 2
                lines += value.map { Line(indent: depth, text: $0, isBlockStringContent: true) }
                lines.append(Line(indent: depth, text: "\"\"\""))
            }
            let next = texts.printed(from: index + 1)
            if let trailing = comments.trailing[index], let comment = trailing.first {
                guard next > last else { throw Misplaced(comment: comment) }
                lines[lines.count - 1].comment = comment.text
                lines[lines.count - 1].extraComments = trailing.dropFirst().map(\.text)
            }
            index = next
        }
        return lines
    }

    /// The tokens from `first` through `last` on one line at `indent`, when they hold no block string and no list
    /// that must break, and fit.
    func oneLine(_ first: Int, _ last: Int, indent: Int) throws(Misplaced) -> Line? {
        guard !texts.holdsBlockString(first, last), !hasMustBreak(first, last, excluding: nil),
              indent + texts.width(first, last) <= Line.widthLimit
        else { return nil }
        return try flat(first, last, indent: indent).first
    }

    /// Whether the tokens from `first` through `last` fit on their line at `indent` (6.3); a block string's value
    /// keeps its own lines and doesn't count.
    private func fits(_ first: Int, _ last: Int, indent: Int) -> Bool {
        guard texts.holdsBlockString(first, last) else { return indent + texts.width(first, last) <= Line.widthLimit }
        guard let lines = try? flat(first, last, indent: indent) else { return false }
        return lines.allSatisfy { $0.isBlockStringContent || $0.width <= Line.widthLimit }
    }

    /// Whether a breakable list from `first` through `last`, other than `excluding`, must break.
    private func hasMustBreak(_ first: Int, _ last: Int, excluding: Int?) -> Bool {
        let lower = breakableIndex(startingAtOrAfter: first)
        let upper = breakableIndex(startingAtOrAfter: last + 1)
        var count = mustBreakBefore[upper] - mustBreakBefore[lower]
        if let excluding, mustBreak[excluding], (first...last).contains(lists.all[excluding].start) { count -= 1 }
        return count > 0
    }

    /// The first breakable list from `first` through `last` that prints, other than `excluding`: a list that is
    /// inside no other list there (6.5 steps 3 and 5).
    private func firstBreakableList(_ first: Int, _ last: Int, excluding: Int?) -> ItemList? {
        var position = breakableIndex(startingAtOrAfter: first)
        while position < lists.breakable.count {
            let list = lists.all[lists.breakable[position]]
            guard list.start <= last else { return nil }
            if list.id != excluding, list.end <= last, texts.isPrinted[list.start] { return list }
            position += 1
        }
        return nil
    }

    /// The place, in the breakable lists ordered by first token, of the first that starts at `token` or after it.
    private func breakableIndex(startingAtOrAfter token: Int) -> Int {
        var low = 0
        var high = lists.breakable.count
        while low < high {
            let middle = (low + high) / 2
            if lists.all[lists.breakable[middle]].start < token { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
