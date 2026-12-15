import NamusSyntax

/// The slot placements of a screen or a component that name one of its actions (spec 5.6), such as `save()` in
/// `Button("Save") { save() }`. Each is N1053, a structure check (5.12), and every other rule takes the place it
/// stands in as if it were not there, except that a place it leaves with no view is not reported as empty.
struct ActionPlacements: Sendable {
    /// The names of the declaration's actions.
    private let actions: Set<String>

    /// No action placements: those of a declaration with no actions.
    static let none = ActionPlacements(actions: [])

    private init(actions: Set<String>) {
        self.actions = actions
    }

    /// The action placements of `declaration`, a screen or a component of `tree`: its `action` members' names.
    init(of declaration: SyntaxNode, in tree: SyntaxTree) {
        let members = declaration.node(.memberBlock)?.nodes ?? []
        actions = Set(members.compactMap { member in
            guard MemberTable.kind(of: member, in: tree) == .action else { return nil }
            return member.ownTokens.filter { $0.kind == .name }.dropFirst().first.map(tree.text)
        })
    }

    /// Whether `node` is a slot placement whose name is one of the actions.
    func contains(_ node: SyntaxNode, in tree: SyntaxTree) -> Bool {
        guard node.kind == .slotPlacement, let name = node.ownTokens.first else { return false }
        return actions.contains(tree.text(name))
    }

    /// The action placements in `node`, at any depth, in source order.
    func all(in node: SyntaxNode, of tree: SyntaxTree) -> [SyntaxNode] {
        guard !actions.isEmpty else { return [] }
        var found: [SyntaxNode] = []
        var pending = [node]
        while let next = pending.popLast() {
            if contains(next, in: tree) { found.append(next) }
            pending += next.nodes.reversed()
        }
        return found
    }
}
