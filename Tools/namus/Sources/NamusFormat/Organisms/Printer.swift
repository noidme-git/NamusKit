import NamusSyntax

/// Prints a file's syntax tree in the canonical format (spec 6.3 to 6.10): the Print of fmt(x) = Print(Parse(x)) (6.1).
///
/// The file, each block, an arm's statements and a call's modifiers are lists of lines: their items each start a
/// line, in the order of 6.6 and 6.7, with the blank lines of 6.6 and the comments of 6.8. An item's text up to its
/// first block's `{`, and each line from a `}` to the next `{`, is printed by PrintItem (6.5), which breaks lines only
/// at bracket lists and clause lists.
struct Printer {
    /// A comment the printer can't keep where it stands (N1035).
    struct Misplaced: Error {
        /// The comment.
        let comment: Comment
    }

    /// The syntax tree, by index.
    let tree: LayoutTree
    /// The lists of 6.8: the file, the blocks, the breakable lists, the modifiers and the arms' statements.
    let lists: Lists
    /// The comments and blank lines between the tokens.
    let gaps: Gaps
    /// Where each comment prints (6.8).
    let comments: Attachments
    /// The tokens as the format writes them, with their spaces and widths.
    let texts: TokenTexts
    /// Whether each list must break (6.5): a comment stands inside it or it holds a block string. A list that holds
    /// one that must break holds that comment or that block string too.
    let mustBreak: [Bool]
    /// For the breakable lists in order of their first token, how many before each must break.
    let mustBreakBefore: [Int]

    init(_ syntax: SyntaxTree) {
        tree = LayoutTree(syntax)
        lists = Lists(tree)
        gaps = Gaps(tree)
        comments = Attachments(tree: tree, lists: lists, gaps: gaps)
        texts = TokenTexts(tree: tree, gaps: gaps)
        let texts = texts
        let gaps = gaps
        mustBreak = lists.all.map { list in
            list.isBreakable && (gaps.hasComments(after: list.start, through: list.end)
                || texts.holdsBlockString(list.start, list.end))
        }
        var before = [0]
        for list in lists.breakable { before.append(before[before.count - 1] + (mustBreak[list] ? 1 : 0)) }
        mustBreakBefore = before
    }

    /// The file's lines, or the first comment no rule places.
    func file() throws(Misplaced) -> [Line] {
        if let misplaced = comments.misplaced { throw Misplaced(comment: misplaced) }
        let file = lists.file
        var lines = commentLines(comments.header, indent: 0, keepingBlankLines: true)
        if !lines.isEmpty { lines.append(.blank) }
        let imports = file.items.filter { tree.kind($0) == .importDeclaration }
        for item in sortedImports(imports) {
            lines += commentLines(comments.leading[item] ?? [], indent: 0, keepingBlankLines: true)
            lines += try self.item(item, indent: 0)
        }
        for (number, item) in file.items.filter({ tree.kind($0) != .importDeclaration }).enumerated() {
            if number > 0 || !imports.isEmpty { lines.append(.blank) }
            lines += commentLines(comments.leading[item] ?? [], indent: 0, keepingBlankLines: true)
            lines += try self.item(item, indent: 0)
        }
        return lines + danglingLines(of: file, after: lines, indent: 0)
    }

    // MARK: - Lists of lines

    /// A list of lines (6.6): its items in their order, each after its leading comments, with the blank lines of a
    /// member block or of any other list, then its dangling comments.
    func lines(of list: ItemList, indent: Int) throws(Misplaced) -> [Line] {
        var memberBlankLines = false
        if case .lines(_, let isMemberBlock) = list.shape { memberBlankLines = isMemberBlock }
        var lines: [Line] = []
        var previous: (rank: Int, isMultiline: Bool)?
        for (item, rank) in ordered(list) {
            let body = try self.item(item, indent: indent)
            let isMultiline = body.count > 1
            if let previous {
                let hadBlankLine = comments.hasBlankLine(before: item, in: tree, gaps: gaps)
                let blank = memberBlankLines
                    ? ItemOrder.isNewGroup(rank, after: previous.rank) || previous.isMultiline || isMultiline
                        || hadBlankLine
                    : hadBlankLine
                if blank { lines.append(.blank) }
            }
            lines += commentLines(comments.leading[item] ?? [], indent: indent, keepingBlankLines: true)
            lines += body
            previous = (rank, isMultiline)
        }
        return lines + danglingLines(of: list, after: lines, indent: indent)
    }

    /// A list's items with their ranks, in the order they print: by rank, and in source order within a rank.
    private func ordered(_ list: ItemList) -> [(item: Int, rank: Int)] {
        let ranked: [(item: Int, rank: Int)]
        switch list.shape {
        case .lines(let order, _):
            ranked = list.items.map { ($0, order.rank(of: tree.kind($0), keyword: tree.firstWord($0))) }
        case .modifiers:
            // A modifier's name is the token after its `.`.
            let names = list.items.map { tree.text(tree.content($0).lowerBound + 1) }
            ranked = Array(zip(list.items, ItemOrder.modifierRanks(names)))
        default:
            ranked = list.items.map { ($0, 0) }
        }
        return ranked.enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map(\.element)
    }

    /// The imports sorted by path, in code point order, then by name (6.10).
    private func sortedImports(_ imports: [Int]) -> [Int] {
        let keys = imports.map { item -> (path: [UInt32], name: [UInt32]) in
            let tokens = tree.childTokens(item)
            let name = tokens.count > 1 ? tree.text(tokens[1]) : ""
            let path = tokens.first { tree.tokens[$0].kind == .stringLiteral }
                .flatMap { LiteralSpelling.value(tree.tokens[$0], in: tree.source.bytes) } ?? ""
            return (path.unicodeScalars.map(\.value), name.unicodeScalars.map(\.value))
        }
        return imports.indices.sorted { lhs, rhs in
            if keys[lhs].path != keys[rhs].path { return keys[lhs].path.lexicographicallyPrecedes(keys[rhs].path) }
            if keys[lhs].name != keys[rhs].name { return keys[lhs].name.lexicographicallyPrecedes(keys[rhs].name) }
            return lhs < rhs
        }.map { imports[$0] }
    }

    /// A list's dangling comments (6.8 rule 3), after `lines`, with one blank line before them if the source had one
    /// and the list has items.
    private func danglingLines(of list: ItemList, after lines: [Line], indent: Int) -> [Line] {
        guard let dangling = comments.dangling[list.id], let first = dangling.first else { return [] }
        let blank = !lines.isEmpty && first.blankBefore ? [Line.blank] : []
        return blank + commentLines(dangling, indent: indent, keepingBlankLines: true)
    }

    /// Comments on lines of their own at `indent`; a blank line between two of them is kept as one, except in a
    /// broken list (6.6).
    func commentLines(_ comments: [Comment], indent: Int, keepingBlankLines: Bool) -> [Line] {
        var lines: [Line] = []
        for (number, comment) in comments.enumerated() {
            if keepingBlankLines, number > 0, comment.blankBefore { lines.append(.blank) }
            lines.append(Line(indent: indent, text: comment.text))
        }
        return lines
    }

    // MARK: - Items

    /// An item's lines, without its leading comments: the text up to its modifiers, then a view call's modifiers.
    func item(_ node: Int, indent: Int) throws(Misplaced) -> [Line] {
        switch ProductionRule(tree.kind(node)) {
        case .matchArm:
            return try arm(node, indent: indent)
        case .inlineBlock:
            if let line = try inlineLine(node, indent: indent) { return [line] }
        default:
            break
        }
        let modifiers = lists.modifiers(of: node)
        let end = modifiers?.start ?? tree.content(node).upperBound
        let call: [Line]
        if let line = try inlineCallLine(node, through: end, indent: indent) {
            call = [line]
        } else {
            call = try blockLines(node, through: end, indent: indent)
        }
        guard let modifiers else { return call }
        // Modifiers stand at the call's indent after a line that starts with its `}` or `)`, else one level deeper.
        let callEnd = call.last?.text.first
        let modifierIndent = callEnd == "}" || callEnd == ")" ? indent : indent + 2
        return call + (try self.lines(of: modifiers, indent: modifierIndent))
    }

    /// An item's text through `end`, printed by PrintItem up to each block's `{` and from its `}`, with the block's
    /// items between.
    private func blockLines(_ node: Int, through end: Int, indent: Int) throws(Misplaced) -> [Line] {
        var lines: [Line] = []
        var position = tree.content(node).lowerBound
        for block in blocksOnLines(in: node, through: end) {
            lines += try run(position, tree.nodes[block].first, indent: indent)
            if let list = lists.block(block) { lines += try self.lines(of: list, indent: indent + 2) }
            position = tree.nodes[block].last
        }
        return lines + (try run(position, end, indent: indent))
    }

    /// A match arm (6.6): on one line when its body is one plain statement with no comment and the line fits, else
    /// its head, then its statements on lines of their own; `case .idle => {}` when it does nothing.
    private func arm(_ node: Int, indent: Int) throws(Misplaced) -> [Line] {
        let content = tree.content(node)
        guard let statements = lists.statements(ofArm: node) else {
            return try run(content.lowerBound, content.upperBound, indent: indent)
        }
        if statements.items.isEmpty {
            return try run(content.lowerBound, content.upperBound, indent: indent)
                + commentLines(comments.dangling[statements.id] ?? [], indent: indent + 2, keepingBlankLines: true)
        }
        if statements.items.count == 1, isPlain(statements.items[0]),
           !gaps.hasComments(after: statements.start, through: statements.end),
           let line = try oneLine(content.lowerBound, content.upperBound, indent: indent) {
            return [line]
        }
        return try run(content.lowerBound, statements.start, indent: indent)
            + lines(of: statements, indent: indent + 2)
    }

    /// An `on` handler or an alert button on one line with its block inline, `on tap { open(contact) }`, when the
    /// block holds one plain statement and no comment, and the line fits (6.6).
    private func inlineLine(_ node: Int, indent: Int) throws(Misplaced) -> Line? {
        guard let block = tree.childNodes(node).first(where: { tree.kind($0) == .block }),
              let list = lists.block(block), list.items.count == 1, isPlain(list.items[0]),
              !gaps.hasComments(after: list.start, through: list.end)
        else { return nil }
        let content = tree.content(node)
        return try oneLine(content.lowerBound, content.upperBound, indent: indent)
    }

    /// A view call through `end` on one line with its block inline, `Button("Add") { on tap { add() } }`, when the
    /// block holds one `on` handler printed with an inline block and no comment, and the line fits (6.6).
    private func inlineCallLine(_ node: Int, through end: Int, indent: Int) throws(Misplaced) -> Line? {
        guard tree.kind(node) == .viewCall,
              let block = tree.childNodes(node).first(where: { tree.kind($0) == .callBlock }),
              let list = lists.block(block), list.items.count == 1, tree.kind(list.items[0]) == .onHandler,
              !gaps.hasComments(after: list.start, through: list.end),
              try inlineLine(list.items[0], indent: indent + 2) != nil
        else { return nil }
        return try oneLine(tree.content(node).lowerBound, end, indent: indent)
    }

    /// Whether a statement holds no block and no modifier.
    private func isPlain(_ statement: Int) -> Bool {
        var pending = [statement]
        while let node = pending.popLast() {
            if ProductionRule(tree.kind(node)).isBlock || lists.modifiers(of: node) != nil { return false }
            pending += tree.childNodes(node)
        }
        return true
    }

    /// The blocks of an item that print on lines of their own, in order: those up to `end` that are not inside
    /// another, leaving out each empty block, which prints as `{}` on its header's line (6.6).
    private func blocksOnLines(in node: Int, through end: Int) -> [Int] {
        var found: [Int] = []
        var pending = Array(tree.childNodes(node).reversed())
        while let next = pending.popLast() {
            guard tree.nodes[next].first <= end else { continue }
            guard ProductionRule(tree.kind(next)).isBlock else {
                pending += tree.childNodes(next).reversed()
                continue
            }
            let isEmpty = lists.block(next)?.items.isEmpty == true
                && !gaps.hasComments(after: tree.nodes[next].first, through: tree.nodes[next].last)
            if !isEmpty { found.append(next) }
        }
        return found
    }
}
