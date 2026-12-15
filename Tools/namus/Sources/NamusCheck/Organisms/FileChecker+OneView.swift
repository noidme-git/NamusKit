import NamusSyntax

// One view (spec 8.10.2): the root view of a screen or a component, a slot fill, the content of an atom, the block of
// a `for`, `bottom`, the block of a `ToolbarItem` and an arm of a `match` over a source each hold one view, which is
// what their statements give once lowered (9.6).

extension FileChecker {
    /// The statements among `statements` that give a node once lowered (9.6), in order: a call, a `for`, and a
    /// `match` over a source with no `{}` arm each give one; an `if` gives those of its blocks, and any other
    /// `match` those of its arms. A construct of chapter 10 is taken to give one, and a slot placement that names an
    /// action none, as if it were not there (5.6). `leftOut` tells whether one was. Walked with a stack, since no
    /// bracket bounds how long an `else if` chain is.
    func nodeGivers(_ statements: [SyntaxNode], leftOut: inout Bool) -> [SyntaxNode] {
        var givers: [SyntaxNode] = []
        var pending = Array(statements.reversed())
        while let statement = pending.popLast() {
            switch statement.kind {
            case .ifStatement:
                let branches = statement.nodes.filter { $0.kind == .block || $0.kind == .ifStatement }
                pending += branches.flatMap { $0.kind == .block ? $0.nodes : [$0] }.reversed()
            case .matchStatement:
                let bodies = Self.arms(of: statement).compactMap { $0.node(.armBody) }
                if isSourceMatch(statement), !bodies.contains(where: Self.isEmptyArm) {
                    givers.append(statement)
                } else {
                    pending += bodies.flatMap(\.nodes).reversed()
                }
            default:
                if actionPlacements.contains(statement, in: tree) {
                    leftOut = true
                } else {
                    givers.append(statement)
                }
            }
        }
        return givers
    }

    /// The rule of one view: `statements`, which stand where one view goes, give exactly one node. None is N0403 at
    /// `opening`, the place's opening `{` or the name of a screen or a component, with the message `missing`, unless
    /// a slot placement that names an action left the place empty (5.6); more than one is D25, at the first token of
    /// the statement that gives the second.
    mutating func oneView(
        _ statements: [SyntaxNode], opening: SourceSpan,
        missing: String = "One view goes here, and nothing here draws one."
    ) {
        var leftOut = false
        let givers = nodeGivers(statements, leftOut: &leftOut)
        if givers.isEmpty, !leftOut {
            report(.missingProperty, at: opening, rule: "8.10.2", missing)
        } else if givers.count > 1, let first = givers[1].tokens.first {
            reportLater("more than one view where one goes", at: span(first))
        }
    }

    /// The rule of one view for the block `block`, at its opening `{`.
    mutating func oneView(in block: SyntaxNode?) {
        guard let block, let open = block.tokens.first else { return }
        oneView(block.nodes, opening: span(open))
    }

    /// The arms of a `match`, in order.
    static func arms(of match: SyntaxNode) -> [SyntaxNode] {
        match.node(.armBlock)?.nodes.filter { $0.kind == .matchArm } ?? []
    }

    /// Whether an arm's body is `{}`, which draws nothing.
    static func isEmptyArm(_ body: SyntaxNode) -> Bool {
        body.nodes.isEmpty
    }

    /// Whether `match` matches a source's phases: its value's type is `loadable<T>`.
    func isSourceMatch(_ match: SyntaxNode) -> Bool {
        guard let subject = match.nodes.first else { return false }
        if case .loadable? = model.types[CheckedModel.NodeID(subject, in: tree)] { return true }
        return false
    }
}
