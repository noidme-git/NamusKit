import NamusSyntax

/// What 6.1 says formatting keeps of a source file with no error, read from its syntax tree, so a file and its
/// canonical form can be compared.
///
/// ``tree`` is FP2's syntax tree without comments, blank lines and positions, with the changes of 6.2 that have one
/// result made: no line end, no trailing comma, no empty argument list before a call's block, no source's type, no
/// `try` before `await`, each literal as 6.9 writes it. Every other comma stays, so a comma the printer adds or loses
/// between two elements shows. Where 6.2 lets the formatter reorder (members, the items of a call's block, an alert and
/// an example, modifiers, imports), each list's items are put in an order of their own that keeps the order of items of
/// one kind. So a tree and its canonical form give the same text, while one that loses an item, adds one, or moves a
/// statement past another doesn't.
///
/// ``comments`` is FP4's comments: each one's text as 6.9 writes it, after where it stands (6.8), read from the
/// tokens beside it: the item it leads, the innermost item it ends, the list it dangles in, or the file's header.
struct FileMeaning: Equatable {
    /// The syntax tree, as FP2 compares it.
    let tree: String
    /// Each comment and where it stands, sorted.
    let comments: [String]

    init(_ file: SourceFile) {
        let index = TreeIndex(Parser.parse(file))
        tree = index.meanings[index.root]
        comments = index.commentPlaces().sorted()
    }

    /// Where `self` and `other` first differ, the tree first, or nil when they don't.
    func difference(from other: FileMeaning) -> String? {
        treeDifference(from: other) ?? commentDifference(from: other)
    }

    /// Where the trees of `self` and `other` first differ, with a little of each around it, or nil when they don't.
    func treeDifference(from other: FileMeaning) -> String? {
        tree == other.tree ? nil : "the trees differ: " + Self.firstDifference(tree, other.tree)
    }

    /// The comments only one of `self` and `other` holds where they stand, or nil when they hold the same.
    func commentDifference(from other: FileMeaning) -> String? {
        guard comments != other.comments else { return nil }
        let removed = comments.filter { !other.comments.contains($0) }
        let added = other.comments.filter { !comments.contains($0) }
        return "the comments differ: before only \(removed), after only \(added)"
    }

    /// The text around the first character where `lhs` and `rhs` differ.
    private static func firstDifference(_ lhs: String, _ rhs: String) -> String {
        let common = zip(lhs, rhs).prefix { $0 == $1 }.count
        let start = max(common - 80, 0)
        return "…" + String(lhs.dropFirst(start).prefix(160)) + "… became …" + String(rhs.dropFirst(start).prefix(160))
            + "…"
    }
}

/// A syntax tree with each node by number, read through the tree's public interface, and the meaning of each node.
private struct TreeIndex {
    /// A child of a node: another node or a token, by number.
    enum Child {
        case node(Int)
        case token(Int)
    }

    /// A node: its kind, its parent, its children, and its first and last tokens that are not line ends.
    struct Node {
        let kind: SyntaxKind
        let parent: Int
        var children: [Child] = []
        var first = Int.max
        var last = -1
    }

    /// A node being walked: its number, its children, and the next of them to walk.
    struct Visit {
        let node: Int
        let children: [SyntaxElement]
        var next = 0
    }

    /// The file's bytes.
    let bytes: [UInt8]
    /// Every token of the file, in order.
    let tokens: [Token]
    /// The nodes; the root is first, and a node's children come after it.
    private(set) var nodes: [Node]
    /// Each token's node.
    private(set) var tokenParents: [Int]
    /// Each node's meaning: its kind, then its children's meanings and tokens.
    private(set) var meanings: [String] = []

    /// The root, the file.
    let root = 0

    init(_ tree: SyntaxTree) {
        bytes = tree.source.bytes
        tokens = tree.lexed.tokens
        var nodes = [Node(kind: tree.root.kind, parent: -1)]
        var tokenParents = Array(repeating: -1, count: tokens.count)
        var pending = [Visit(node: 0, children: tree.root.children)]
        var nextToken = 0
        while var top = pending.popLast() {
            guard top.next < top.children.count else { continue }
            let element = top.children[top.next]
            top.next += 1
            pending.append(top)
            switch element {
            case .token:
                nodes[top.node].children.append(.token(nextToken))
                tokenParents[nextToken] = top.node
                nextToken += 1
            case .node(let child):
                nodes.append(Node(kind: child.kind, parent: top.node))
                nodes[top.node].children.append(.node(nodes.count - 1))
                pending.append(Visit(node: nodes.count - 1, children: child.children))
            }
        }
        for index in nodes.indices.reversed() {
            for child in nodes[index].children {
                switch child {
                case .token(let token) where tokens[token].kind != .newline:
                    nodes[index].first = min(nodes[index].first, token)
                    nodes[index].last = max(nodes[index].last, token)
                case .node(let node):
                    nodes[index].first = min(nodes[index].first, nodes[node].first)
                    nodes[index].last = max(nodes[index].last, nodes[node].last)
                default:
                    break
                }
            }
        }
        self.nodes = nodes
        self.tokenParents = tokenParents
        meanings = Array(repeating: "", count: nodes.count)
        for index in nodes.indices.reversed() { meanings[index] = meaning(of: index) }
    }

    // MARK: - FP2

    /// The meaning of the node at `index`, from its children's meanings.
    private func meaning(of index: Int) -> String {
        let node = nodes[index]
        var children = node.children
        if node.kind == .viewCall { children = withoutEmptyArgumentsBeforeABlock(children) }
        if node.kind == .sourceMember { children = withoutWrittenType(children) }
        if node.kind == .effectCall { children = withoutTryBeforeAwait(children) }
        let reordered = Self.reorderedLists.contains(node.kind)
        var parts: [String] = []
        var items: [(key: String, meaning: String)] = []
        for child in children {
            switch child {
            case .token(let token):
                if let text = text(ofToken: token) { parts.append(text) }
            case .node(let child) where reordered || nodes[child].kind == .modifier:
                items.append((key(ofItem: child, in: node.kind), meanings[child]))
            case .node(let child):
                parts.append(meanings[child])
            }
        }
        // A stable sort by key: items of one kind keep their order, and the kinds take an order of their own.
        let sorted = items.enumerated().sorted { ($0.element.key, $0.offset) < ($1.element.key, $1.offset) }
        return "(\(node.kind) " + (parts + sorted.map(\.element.meaning)).joined(separator: " ") + ")"
    }

    /// The lists whose items 6.2 lets the formatter reorder, besides a view call's modifiers: the file's imports,
    /// a member block's members, and the items of a function's block, a call's block, an alert and an example.
    private static let reorderedLists: Set<SyntaxKind> = [
        .file, .memberBlock, .functionBlock, .callBlock, .alertBlock, .exampleBlock
    ]

    /// The kinds of statement, whose order is behaviour and never changes (6.2, 6.7).
    private static let statements: Set<SyntaxKind> = [
        .letStatement, .effectCall, .expressionStatement, .doStatement, .returnStatement, .ifStatement, .forStatement,
        .matchStatement, .viewCall, .slotPlacement
    ]

    /// The key the items of a reordered list are sorted by: items with one key keep their order. Declarations and
    /// statements each share one key; an import's key is its meaning, since imports are sorted; a modifier's is its
    /// name; and any other item's is its kind, with its first word where that word tells kinds apart.
    private func key(ofItem index: Int, in list: SyntaxKind) -> String {
        let kind = nodes[index].kind
        if list == .file { return kind == .importDeclaration ? meanings[index] : "declaration" }
        if kind == .modifier { return "modifier " + text(nodes[index].first + 1) }
        if Self.statements.contains(kind) { return "statement" }
        switch kind {
        // `state` and `persist state` are one kind (6.7); a clause's, a region's and a prompt text's word is its kind.
        case .clause, .regionMember, .promptText: return "\(kind) " + text(nodes[index].first)
        default: return "\(kind)"
        }
    }

    /// The token at `index` as the meaning writes it: a literal as 6.9 writes it, and nothing for a line end, the
    /// end of the file or a trailing comma.
    private func text(ofToken index: Int) -> String? {
        let token = tokens[index]
        switch token.kind {
        case .newline, .endOfFile: return nil
        case .punctuator(.comma) where isTrailing(comma: index): return nil
        case .stringLiteral: return LiteralSpelling.string(token, in: bytes) ?? text(index)
        case .durationLiteral: return LiteralSpelling.duration(token, in: bytes)
        case .blockStringLiteral:
            return "\"\"\"" + (LiteralSpelling.blockStringLines(token, in: bytes) ?? []).joined(separator: "\n")
                + "\"\"\""
        default: return text(index)
        }
    }

    /// Whether the comma at `index` ends a list: the next token that is not a line end closes a bracket. A CommaList
    /// of 3.3 may end with one, and 6.2 makes it a second spelling: a list on one line has none, and a broken bracket
    /// list has one after every element.
    private func isTrailing(comma index: Int) -> Bool {
        let closing: Set<Punctuator?> = [.closeParenthesis, .closeBracket, .greaterThan]
        return closing.contains(punctuator(contentToken(from: index + 1)))
    }

    /// The source text of the token at `index`.
    private func text(_ index: Int) -> String {
        String(decoding: bytes[tokens[index].range], as: UTF8.self)
    }

    // MARK: - FP4

    /// Each comment's place and text: `header`, `leads` and the item after it, `ends` and the item it trails,
    /// `dangles in` and its list (6.8).
    func commentPlaces() -> [String] {
        let header = headerEnd()
        var places: [String] = []
        for (index, token) in tokens.enumerated() {
            for trivia in token.leadingTrivia where trivia.kind == .lineComment || trivia.kind == .docComment {
                let text = LiteralSpelling.comment(String(decoding: bytes[trivia.range], as: UTF8.self))
                let place = trivia.range.lowerBound < header ? "header" : place(of: trivia, before: index)
                places.append(place + " " + text)
            }
        }
        return places
    }

    /// Where the comment `comment`, in the ignored text before the token at `index`, stands.
    private func place(of comment: Trivia, before index: Int) -> String {
        let next = contentToken(from: index)
        let previous = contentToken(before: index)
        let opening: Set<Punctuator> = [.openBrace, .openParenthesis, .openBracket, .fatArrow]
        let leads = isOwnLine(comment.range.lowerBound)
            || previous.flatMap { punctuator($0) }.map { opening.contains($0) } == true
        if leads, let previous, let arm = armDanglingIn(after: previous, before: next) {
            return "dangles in " + meanings[arm]
        }
        if leads {
            if tokens[next].kind == .endOfFile { return "dangles in the file" }
            if let closing = punctuator(next), [.closeBrace, .closeParenthesis, .closeBracket].contains(closing) {
                return "dangles in " + meanings[tokenParents[next]]
            }
            return "leads " + meanings[outermost(from: tokenParents[next]) { $0.first == next }]
        }
        guard var end = previous else { return "nowhere" }
        if punctuator(end) == .comma, let before = contentToken(before: end) { end = before }
        let item = innermostItem(endingAt: end) ?? outermost(from: tokenParents[end]) { $0.last == end }
        return "ends " + meanings[item]
    }

    /// The nodes whose child nodes are the items of a list (6.8): the file, every block, bracket list and clause
    /// list, and an arm's body.
    private static let listOwners: Set<SyntaxKind> = [
        .file, .memberBlock, .block, .functionBlock, .callBlock, .alertBlock, .exampleBlock, .propertyBlock,
        .fieldBlock, .caseBlock, .armBlock, .armBody, .parameters, .arguments, .payloadFields, .listLiteral,
        .mapLiteral, .clause, .givenLine, .expectation
    ]

    /// The innermost item that ends at the token `end`, which a comment after that token trails (6.8 rule 6): a
    /// modifier, say, rather than the view call it ends. Nil when no item ends there.
    private func innermostItem(endingAt end: Int) -> Int? {
        var node = tokenParents[end]
        while node > root, nodes[node].last == end {
            let parent = nodes[node].parent
            let kind = nodes[node].kind
            if kind == .modifier || Self.listOwners.contains(nodes[parent].kind)
                || nodes[parent].kind == .matchArm && kind == .pattern {
                return node
            }
            node = parent
        }
        return nil
    }

    /// The match arm whose statements a comment between the tokens `previous` and `next` dangles in: an arm's
    /// statements run from its `=>` to the next `case` or the match's `}` (6.8), so a comment there that no statement
    /// of the arm follows dangles in it, as does one before an arm's `{}`.
    private func armDanglingIn(after previous: Int, before next: Int) -> Int? {
        let nextParent = nodes[tokenParents[next]].kind
        let endsArm = nextParent == .matchArm && text(next) == "case"
            || nextParent == .armBlock && punctuator(next) == .closeBrace
            || nextParent == .armBody && punctuator(next) == .openBrace
        guard endsArm else { return nil }
        var node = tokenParents[previous]
        while node >= 0 {
            switch nodes[node].kind {
            case .matchArm:
                let arrow = nodes[node].children.compactMap { child -> Int? in
                    if case .token(let token) = child, punctuator(token) == .fatArrow { token } else { nil }
                }.first
                return arrow.map { previous >= $0 } == true ? node : nil
            case .armBlock where nodes[node].first == previous:
                // The match's `{`: before its first arm.
                return nil
            default:
                node = nodes[node].parent
            }
        }
        return nil
    }

    /// The outermost node from `node` up, inside the file, for which `holds` is true all the way.
    private func outermost(from node: Int, while holds: (Node) -> Bool) -> Int {
        var node = node
        while nodes[node].parent > root, holds(nodes[nodes[node].parent]) { node = nodes[node].parent }
        return node
    }

    /// The offset before which the comments at the start of the file are its header: the start of the last blank
    /// line after a comment and before the first token (6.8 rule 1), or 0 when there is none.
    private func headerEnd() -> Int {
        guard let first = tokens.first else { return 0 }
        var lineIsBlank = true
        var sawComment = false
        var end = 0
        for trivia in first.leadingTrivia {
            switch trivia.kind {
            case .whitespace: break
            case .lineTerminator:
                if lineIsBlank, sawComment { end = trivia.range.lowerBound }
                lineIsBlank = true
            case .lineComment, .docComment:
                sawComment = true
                lineIsBlank = false
            }
        }
        return end
    }

    /// The first token at `index` or after it that is not a line end.
    private func contentToken(from index: Int) -> Int {
        var token = index
        while tokens[token].kind == .newline { token += 1 }
        return token
    }

    /// The last token before `index` that is not a line end, if any.
    private func contentToken(before index: Int) -> Int? {
        var token = index - 1
        while token >= 0, tokens[token].kind == .newline { token -= 1 }
        return token >= 0 ? token : nil
    }

    /// The punctuator the token at `index` is, if any.
    private func punctuator(_ index: Int) -> Punctuator? {
        if case .punctuator(let punctuator) = tokens[index].kind { punctuator } else { nil }
    }

    /// Whether only spaces and tabs come before `offset` on its line.
    private func isOwnLine(_ offset: Int) -> Bool {
        var start = offset
        while start > 0, bytes[start - 1] == UInt8(ascii: " ") || bytes[start - 1] == UInt8(ascii: "\t") {
            start -= 1
        }
        return start == 0 || bytes[start - 1] == UInt8(ascii: "\n") || bytes[start - 1] == UInt8(ascii: "\r")
    }
}

// MARK: - What 6.2 leaves out

private extension TreeIndex {
    /// A view call's children without its argument list when that list is empty and a block follows it (6.2).
    func withoutEmptyArgumentsBeforeABlock(_ children: [Child]) -> [Child] {
        let nodeKinds = children.compactMap { child -> SyntaxKind? in
            if case .node(let node) = child { nodes[node].kind } else { nil }
        }
        guard nodeKinds.contains(.callBlock) else { return children }
        return children.filter { child in
            guard case .node(let node) = child, nodes[node].kind == .arguments else { return true }
            return nodes[node].children.contains { if case .node = $0 { true } else { false } }
        }
    }

    /// A source's children without its written type and the `:` before it (6.2 item 7).
    func withoutWrittenType(_ children: [Child]) -> [Child] {
        guard let type = children.firstIndex(where: { child in
            if case .node(let node) = child { nodes[node].kind == .typeSpec } else { false }
        }), type > 0, case .token(let colon) = children[type - 1], punctuator(colon) == .colon else { return children }
        return Array(children[..<(type - 1)] + children[(type + 1)...])
    }

    /// An effect call's children without a `try` that stands directly before `await` (6.2 item 8); `try?` stays.
    func withoutTryBeforeAwait(_ children: [Child]) -> [Child] {
        children.enumerated().filter { offset, child in
            guard case .token(let token) = child, text(token) == "try", offset + 1 < children.count,
                  case .token(let next) = children[offset + 1] else { return true }
            return text(next) != "await"
        }.map(\.element)
    }
}
