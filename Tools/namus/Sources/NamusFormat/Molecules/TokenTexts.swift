import NamusSyntax

/// The tokens of a file as the canonical format writes them on a line: each token's text (6.9), whether it is
/// printed at all (6.2), and whether a space comes before it (6.4), with the widths of runs of them (6.3).
struct TokenTexts {
    /// Each token's text; a block string's is its opening `"""`, and its value's lines are in ``blockLines``.
    private(set) var texts: [String]
    /// The lines of each block string's value, by token.
    private(set) var blockLines: [Int: [String]] = [:]
    /// Whether each token is printed: line ends, the end of the file, a CommaList's trailing comma and an empty
    /// argument list before a call's block are not (6.2). A broken bracket list prints a comma after each element.
    private(set) var isPrinted: [Bool]
    /// Whether a space comes before each printed token when it follows the printed token before it on a line.
    private(set) var spaceBefore: [Bool]
    /// For each token, the width of the printed tokens before it, each with the space before it.
    private var widthBefore: [Int]
    /// For each token, how many block strings come before it.
    private var blockStringsBefore: [Int]
    /// For each token, the first printed token at it or after it.
    private var nextPrinted: [Int]

    /// The brackets that close a CommaList.
    private static let closingBrackets: Set<Punctuator?> = [.closeParenthesis, .closeBracket, .greaterThan]

    init(tree: LayoutTree, gaps: Gaps) {
        let count = tree.tokens.count
        texts = Array(repeating: "", count: count)
        isPrinted = tree.tokens.map { $0.kind != .newline && $0.kind != .endOfFile }
        spaceBefore = Array(repeating: false, count: count)
        widthBefore = Array(repeating: 0, count: count + 1)
        blockStringsBefore = Array(repeating: 0, count: count + 1)
        nextPrinted = Array(repeating: count, count: count + 1)
        for (index, token) in tree.tokens.enumerated() {
            let bytes = tree.source.bytes
            switch token.kind {
            case .stringLiteral: texts[index] = LiteralSpelling.string(token, in: bytes) ?? tree.text(index)
            case .durationLiteral: texts[index] = LiteralSpelling.duration(token, in: bytes)
            case .blockStringLiteral:
                texts[index] = "\"\"\""
                blockLines[index] = LiteralSpelling.blockStringLines(token, in: bytes) ?? []
            case .newline, .endOfFile: break
            default: texts[index] = tree.text(index)
            }
        }
        for node in tree.nodes.indices where ProductionRule(tree.kind(node)).isCommaList {
            if let comma = Self.trailingComma(of: node, in: tree) { isPrinted[comma] = false }
        }
        for node in tree.nodes.indices where tree.kind(node) == .viewCall {
            let children = tree.childNodes(node)
            guard children.contains(where: { tree.kind($0) == .callBlock }),
                  let arguments = children.first(where: { tree.kind($0) == .arguments }),
                  tree.childNodes(arguments).isEmpty,
                  !gaps.hasComments(after: tree.nodes[arguments].first, through: tree.nodes[arguments].last)
            else { continue }
            for token in tree.nodes[arguments].first...tree.nodes[arguments].last { isPrinted[token] = false }
        }
        measure(tree)
    }

    /// The comma just before the closing bracket of the CommaList `node`, when it has one. A FunctionType's `)` is
    /// followed by its `->` and result type, so the closing bracket is the last one among the node's own tokens.
    private static func trailingComma(of node: Int, in tree: LayoutTree) -> Int? {
        guard let closing = tree.childTokens(node).last(where: { closingBrackets.contains(tree.punctuator($0)) })
        else { return nil }
        let beforeClosing = tree.token(before: closing)
        return tree.punctuator(beforeClosing) == .comma ? beforeClosing : nil
    }

    /// Works out the spaces and the running widths.
    private mutating func measure(_ tree: LayoutTree) {
        var previous: Spacing.Side?
        for index in tree.tokens.indices {
            widthBefore[index + 1] = widthBefore[index]
            blockStringsBefore[index + 1] = blockStringsBefore[index] + (blockLines[index] == nil ? 0 : 1)
            guard isPrinted[index] else { continue }
            let side = Spacing.Side(
                punctuator: tree.punctuator(index),
                word: tree.tokens[index].kind == .name ? texts[index] : nil,
                production: tree.kind(tree.tokenParents[index])
            )
            spaceBefore[index] = previous.map { Spacing.hasSpace(between: $0, and: side) } ?? false
            widthBefore[index + 1] += texts[index].unicodeScalars.count + (spaceBefore[index] ? 1 : 0)
            previous = side
        }
        for index in tree.tokens.indices.reversed() {
            nextPrinted[index] = isPrinted[index] ? index : nextPrinted[index + 1]
        }
    }

    /// Whether a block string is among the tokens from `first` through `last`.
    func holdsBlockString(_ first: Int, _ last: Int) -> Bool {
        blockStringsBefore[last + 1] > blockStringsBefore[first]
    }

    /// The width of the printed tokens from `first` through `last` on one line, with the spaces between them; a
    /// block string counts as its opening `"""`.
    func width(_ first: Int, _ last: Int) -> Int {
        let start = nextPrinted[first]
        guard start <= last else { return 0 }
        return widthBefore[last + 1] - widthBefore[start] - (spaceBefore[start] ? 1 : 0)
    }

    /// The first printed token at `index` or after it.
    func printed(from index: Int) -> Int {
        nextPrinted[index]
    }
}
