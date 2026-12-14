import NamusSyntax

/// A syntax tree as the printer reads it: each node by index, with its kind, its children, its parent and the
/// first and last tokens under it, and each token's node.
///
/// It is built with one walk that keeps its own stack, so a chain the parser read with a loop, such as thousands of
/// `+` or `else if`, needs no deep call stack.
struct LayoutTree {
    /// A child of a node: another node, or a token, by index.
    enum Child: Equatable {
        case node(Int)
        case token(Int)
    }

    /// A node of the tree.
    struct Node {
        /// The production it stands for.
        let kind: SyntaxKind
        /// Its parent, or -1 for the root.
        let parent: Int
        /// Its children in source order.
        var children: [Child] = []
        /// The index of its first token, or `Int.max` when it holds none.
        var first = Int.max
        /// The index of its last token, or -1 when it holds none.
        var last = -1
    }

    /// The file.
    let source: SourceFile
    /// Every token of the file, in order.
    let tokens: [Token]
    /// The nodes; the root is first, and a node's children come after it.
    private(set) var nodes: [Node]
    /// Each token's node.
    private(set) var tokenParents: [Int]

    /// The root, the file.
    let root = 0

    /// A node the walk is in: its index, its children in the syntax tree, and the next of them to visit.
    private struct Visit {
        let node: Int
        let children: [SyntaxElement]
        var next = 0
    }

    init(_ tree: SyntaxTree) {
        source = tree.source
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
                let index = nodes.count
                nodes.append(Node(kind: child.kind, parent: top.node))
                nodes[top.node].children.append(.node(index))
                pending.append(Visit(node: index, children: child.children))
            }
        }
        for index in nodes.indices.reversed() {
            for child in nodes[index].children {
                let (first, last) = switch child {
                case .token(let token): (token, token)
                case .node(let node): (nodes[node].first, nodes[node].last)
                }
                nodes[index].first = min(nodes[index].first, first)
                nodes[index].last = max(nodes[index].last, last)
            }
        }
        self.nodes = nodes
        self.tokenParents = tokenParents
    }

    /// The kind of the node at `index`.
    func kind(_ index: Int) -> SyntaxKind { nodes[index].kind }

    /// The nodes that stand directly in the node at `index`.
    func childNodes(_ index: Int) -> [Int] {
        nodes[index].children.compactMap { if case .node(let child) = $0 { child } else { nil } }
    }

    /// The tokens that stand directly in the node at `index`.
    func childTokens(_ index: Int) -> [Int] {
        nodes[index].children.compactMap { if case .token(let token) = $0 { token } else { nil } }
    }

    /// Whether the token at `index` is a line end that ends a statement (4.7).
    func isNewline(_ index: Int) -> Bool { tokens[index].kind == .newline }

    /// The punctuator the token at `index` is, if any.
    func punctuator(_ index: Int) -> Punctuator? {
        if case .punctuator(let punctuator) = tokens[index].kind { punctuator } else { nil }
    }

    /// The token's text as the source writes it.
    func text(_ index: Int) -> String {
        String(decoding: source.bytes[tokens[index].range], as: UTF8.self)
    }

    /// The first and last tokens of the node at `index` that aren't line ends: a modifier's line end before it and
    /// an import's after it are not part of what it shows.
    func content(_ index: Int) -> ClosedRange<Int> {
        var first = nodes[index].first
        var last = nodes[index].last
        while first < last, isNewline(first) { first += 1 }
        while last > first, isNewline(last) { last -= 1 }
        return first...last
    }

    /// The last token before the token at `index` that is not a line end, or -1 when there is none.
    func token(before index: Int) -> Int {
        var token = index - 1
        while token >= 0, isNewline(token) { token -= 1 }
        return token
    }

    /// The text of the first token of the node at `index`, such as a clause's keyword.
    func firstWord(_ index: Int) -> String {
        text(content(index).lowerBound)
    }
}
