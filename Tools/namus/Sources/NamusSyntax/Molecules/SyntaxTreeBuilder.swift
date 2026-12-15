/// Builds a ``SyntaxTree`` as a parser reads, from the leaves up.
///
/// The parser adds tokens in order. Before it reads a production it takes a ``Marker``; once it has read the
/// production, it finishes the marker as a node, which then holds everything added since. A marker taken before an
/// operand can be finished again after the operator and the next operand, which is how a left-associative chain
/// nests: `a - b - c` is `(a - b) - c`. A marker that nothing was added after leaves no node, so the tree has no
/// empty node.
struct SyntaxTreeBuilder {
    /// Where a node will start: a position in the list of children not yet in a node.
    struct Marker {
        fileprivate let position: Int
    }

    private var nodes: [SyntaxTree.Node] = []
    private var elements: [SyntaxTree.Element] = []
    /// Children not yet in a node, with the indexes of their first and last tokens.
    private var pending: [(element: SyntaxTree.Element, tokens: ClosedRange<Int>)] = []

    /// A marker for a node that starts with whatever is added next.
    func start() -> Marker {
        Marker(position: pending.count)
    }

    /// Adds the token at `index` to the node being read.
    mutating func add(token index: Int) {
        pending.append((.token(index), index...index))
    }

    /// Makes everything added since `marker` a node of `kind`, unless nothing was.
    mutating func finish(_ marker: Marker, as kind: SyntaxKind) {
        guard marker.position < pending.count else { return }
        let children = pending[marker.position...]
        let start = elements.count
        elements.append(contentsOf: children.map(\.element))
        let tokens = children[children.startIndex].tokens.lowerBound...children[children.endIndex - 1].tokens.upperBound
        pending.removeSubrange(marker.position...)
        nodes.append(SyntaxTree.Node(kind: kind, children: start..<elements.count, tokens: tokens))
        pending.append((.node(nodes.count - 1), tokens))
    }

    /// The kind of the node finished last that nothing was added after, or nil when the last thing added is a token
    /// or when nothing was added since `marker`.
    func kindOfLastNode(since marker: Marker) -> SyntaxKind? {
        guard marker.position < pending.count, case .node(let index) = pending[pending.count - 1].element else {
            return nil
        }
        return nodes[index].kind
    }

    /// The node finished last, if the last thing added is a node.
    func lastNode() -> SyntaxTree.Node? {
        guard case .node(let index)? = pending.last?.element else { return nil }
        return nodes[index]
    }

    /// The children of `node`, as nodes and token indexes.
    func children(of node: SyntaxTree.Node) -> ArraySlice<SyntaxTree.Element> {
        elements[node.children]
    }

    /// The node at `index`.
    func node(_ index: Int) -> SyntaxTree.Node {
        nodes[index]
    }

    /// The tree: everything added, under one node of `kind` as its root.
    mutating func build(as kind: SyntaxKind, lexed: LexedFile, errors: [SyntaxTree.ReadingError]) -> SyntaxTree {
        finish(Marker(position: 0), as: kind)
        return SyntaxTree(lexed: lexed, nodes: nodes, elements: elements, syntaxErrors: errors)
    }
}
