import NamusSyntax

/// How far each node of a tree reaches down: 1 for a node that holds no node, and one more than the highest node
/// it holds otherwise.
///
/// The grammar reads some chains with a loop, since no bracket bounds them (5.9): binary operators, a conditional's
/// branches, postfix chains and type arguments. So a file of 64 KiB can hold an expression thousands of nodes deep,
/// and a check that walked it by recursion would run out of stack. The heights are found without recursion, once
/// per file, so the check can tell what is too deep to walk before it walks it.
struct NodeHeights: Sendable {
    /// The height of each node, by its index in the tree.
    private let heights: [Int]

    /// The heights of every node of `tree`.
    init(_ tree: SyntaxTree) {
        let root = tree.root
        var heights = Array(repeating: 1, count: root.index + 1)
        var pending: [(node: SyntaxNode, isOpened: Bool)] = [(root, false)]
        while let (node, isOpened) = pending.popLast() {
            let nodes = node.nodes
            if isOpened {
                heights[node.index] = 1 + (nodes.map { heights[$0.index] }.max() ?? 0)
            } else {
                pending.append((node, true))
                pending.append(contentsOf: nodes.map { ($0, false) })
            }
        }
        self.heights = heights
    }

    /// The height of `node`.
    func height(of node: SyntaxNode) -> Int {
        heights[node.index]
    }
}
