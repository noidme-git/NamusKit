import NamusKitLanguage
import NamusSyntax

// Action statements (spec 8.11): each name bound and each value typed; an effect stands only as a statement, written
// `await` exactly when it finishes later (8.11.2); and the rules of 8.11.3 on blocks: what an assignment may write, no
// empty block, the shapes of an effect that finishes later, a block that runs whole, which effect's value a name
// reads, and how deep lists nest.

extension FileChecker {
    /// Checks the block of an `action`, an `on` handler or an alert button (8.11.1), whose list is at depth 1 and
    /// runs from `trigger`. The actions a list run from an event other than a person's action runs are noted, for
    /// the capabilities that need one (0.1 §8).
    mutating func actionBlock(_ block: SyntaxNode?, runFrom trigger: Trigger, in scope: LocalScope) {
        guard let block, holdsStatements(block) else { return }
        if trigger == .event(isPersonsAction: false) {
            personsActions.addRunFromOtherEvent(facts(of: block.nodes).runs)
        }
        var scope = scope
        scope.isAction = true
        scope.trigger = trigger
        statements(block.nodes, at: .top, opensList: false, in: scope)
    }

    /// N0403 at the `{` of a block of an `action`, an `on` handler, an alert button, an action `if` or a `finally`
    /// that holds no statement (8.11.3): it does nothing, and lowering would leave out its list (9.1). Whether the
    /// block holds one.
    private mutating func holdsStatements(_ block: SyntaxNode) -> Bool {
        guard block.nodes.isEmpty else { return true }
        report(.missingProperty, at: block.ownTokens.first.map(span) ?? block.span, rule: "8.11.3",
               "This block holds no statement, so it does nothing. Write what it does, or leave it out.")
        return false
    }

    /// What checking one statement found.
    private struct CheckedStatement {
        /// The result name a `let` introduces.
        var introduced: Symbol?
        /// Whether the statement is an effect that finishes later whose `then` the statements after it lower into.
        var opensThen = false
    }

    /// Checks the statements of one block, in order (8.11.3). A `let` result's name is visible to the end of the
    /// block. Where the place allows one, an effect that finishes later puts the statements after it into its
    /// `then`, a list one level deeper, where the result names before it read another effect's value. In an action
    /// `if`'s block, a statement after one that waits is D43 at its first token. `opensList` says the first
    /// statement opens a list.
    private mutating func statements(
        _ nodes: [SyntaxNode], at place: ActionPlace, opensList: Bool, in scope: LocalScope
    ) {
        var place = place
        var scope = scope
        var opensList = opensList
        var introduced: [Symbol] = []
        var waited = false
        for node in nodes {
            if opensList { listDepth(node, at: place) }
            opensList = false
            if waited {
                if let first = node.tokens.first {
                    reportLater("a statement after one that waits, in the block of an action `if`", at: span(first))
                }
                readNames(in: node, in: scope)
                continue
            }
            let checked = actionStatement(node, at: place, in: scope)
            if checked.opensThen {
                place.depth += 1
                opensList = true
                scope.effectNames.passEffect()
            }
            if let symbol = checked.introduced {
                scope = introducingResult(symbol, into: scope)
                introduced.append(symbol)
            }
            waited = place.isCondition && waits(node)
        }
        reportUnread(introduced, readIn: nodes)
    }

    /// `scope` with the result name `symbol` added (8.11.3).
    private mutating func introducingResult(_ symbol: Symbol, into scope: LocalScope) -> LocalScope {
        var scope = introducing([symbol], into: scope)
        if let declared = symbol.declaredAt { scope.effectNames.addResult(at: declared.start) }
        return scope
    }

    /// N0606 at the first token of `node`, the first statement of a list nested one level deeper than IR lists go
    /// (8.11.3, 11.10), found at step 5. A list inside it is too deep with it, and is not reported again.
    private mutating func listDepth(_ node: SyntaxNode, at place: ActionPlace) {
        let deepest = Limits.standard.actionDepth
        guard place.depth == deepest + 1, let first = node.tokens.first else { return }
        report(.actionsTooDeep, at: span(first), rule: "8.11.3", step: .intermediateRepresentation,
               "This lowers into a list nested \(place.depth) deep, and lists nest at most \(deepest) deep. Call "
               + "an action for the rest.")
    }

    /// Checks one action statement.
    private mutating func actionStatement(
        _ node: SyntaxNode, at place: ActionPlace, in scope: LocalScope
    ) -> CheckedStatement {
        switch node.kind {
        case .expressionStatement:
            guard Self.isAssignment(node) else {
                let opensThen = node.nodes.first.map { callStatement($0, at: place, in: scope) } ?? false
                return CheckedStatement(opensThen: opensThen)
            }
            assignment(node, in: scope)
        case .effectCall:
            return CheckedStatement(opensThen: effectStatement(node, at: place, in: scope)?.opensThen ?? false)
        case .letStatement:
            return letStatement(node, at: place, in: scope)
        case .doStatement:
            doStatement(node, at: place, in: scope)
        case .ifStatement:
            actionIf(node, at: place, in: scope)
        case .forStatement, .matchStatement, .returnStatement:
            if let word = node.tokens.first {
                reportLater("`\(text(word))` in an action", at: span(word))
            }
            readNames(in: node, in: scope)
        default:
            break
        }
        return CheckedStatement()
    }

    /// `let n = await E`: a result name, which must be read (8.4.5), of the effect's result type. A `let` of an
    /// expression is D31.
    private mutating func letStatement(
        _ node: SyntaxNode, at place: ActionPlace, in scope: LocalScope
    ) -> CheckedStatement {
        guard let name = node.ownTokens.first(where: { $0.kind == .name && text($0) != "let" }),
              let value = node.nodes.last else { return CheckedStatement() }
        guard value.kind == .effectCall else {
            if let word = node.tokens.first { reportLater("a `let` of an expression in an action", at: span(word)) }
            readNames(in: value, in: scope)
            return CheckedStatement()
        }
        let effect = effectStatement(value, at: place, in: scope)
        let symbol = Symbol(text(name), .letResult, type: effect?.result, at: span(name), mustBeRead: true,
                            sensitivity: effect?.resultSensitivity ?? .plain)
        return CheckedStatement(introduced: symbol, opensThen: effect?.opensThen ?? false)
    }

    // MARK: - Assignments

    /// An assignment `x = e` (8.11.3): `x` a state, and `e` accepted as its type. An effect that finishes later is
    /// written in the shapes of 8.11.3, and an assignment is none of them: D32 at its first word.
    private mutating func assignment(_ node: SyntaxNode, in scope: LocalScope) {
        let parts = node.nodes
        guard parts.count == 2, let names = Self.names(of: parts[0]) else { return }
        let symbol: Symbol?
        switch written(names, at: parts[0], in: scope) {
        case .state(let state):
            symbol = state
            model.resolutions[CheckedModel.NodeID(parts[0], in: tree)] = state.resolution
            decide(write(of: state, at: parts[0].span), in: scope)
        case .field:
            readNames(in: node, in: scope)
            return
        case .none:
            symbol = nil
        }
        let value = parts[1]
        if value.kind == .effectCall {
            assignedEffect(value, in: scope)
            return
        }
        if value.kind == .callExpression, runs(value) != nil, let calleeNode = value.nodes.first {
            assignedCall(value, at: calleeNode, in: scope)
            return
        }
        guard let symbol, let stateType = symbol.type else {
            _ = self.value(value, in: scope)
            return
        }
        guard let typed = place(value, as: stateType, in: scope) else { return }
        flow(typed, at: value, into: symbol.sensitivity.isSensitive ? .open : .refused("the plain state "
             + "`\(symbol.name)`"))
        boundsOfAssignment(typed, at: value, to: symbol)
    }

    /// What the left side of an assignment names.
    private enum Target {
        /// A state.
        case state(Symbol)
        /// A field of a state: D34, whose construct is the whole assignment.
        case field
        /// Nothing that can be assigned, reported.
        case none
    }

    /// What the left side `names` of an assignment names (8.4.2): a state, or `app.` and a state of the manifest.
    /// Anything else is N1204 at the left side, and a field of a state D34.
    private mutating func written(_ names: [Token], at target: SyntaxNode, in scope: LocalScope) -> Target {
        let first = text(names[0])
        let symbol: Symbol
        var stateNames = 1
        if names.count > 1, first == Root.app.rawValue, lookup(first, in: scope) == nil {
            let field = text(names[1])
            guard memberMeaning(of: .namespace(.root(.app)), field, at: span(names[1]), baseSpan: span(names[0]),
                                in: scope) != nil else { return .none }
            guard let state = context.signatures.appStates.first(where: { $0.name == field }) else {
                reportNotAssignable(target, "`app.\(field)` is no state of the manifest")
                return .none
            }
            symbol = state
            stateNames = 2
        } else {
            guard let found = lookup(first, in: scope) else {
                _ = nameMeaning(first, at: span(names[0]), in: scope)
                return .none
            }
            symbol = found
        }
        switch symbol.resolution {
        case .state, .appState:
            break
        default:
            reportNotAssignable(target, "`\(first)` is no state")
            return .none
        }
        guard names.count == stateNames else {
            reportLater("assigning a field of a state", at: target.span)
            return .field
        }
        return .state(symbol)
    }

    /// N1204 at the left side `target` of an assignment, which names no state (8.11.3); `why` says what it names.
    private mutating func reportNotAssignable(_ target: SyntaxNode, _ why: String) {
        report(.notAssignable, at: target.span, rule: "8.11.3", "Only a state can be assigned, and \(why).")
    }

    /// `x = await E` (8.11.3): the words held to the effect as 8.11.2 says, and an effect that finishes later,
    /// written `await`, D32 at its first word, since an assignment is none of its shapes.
    private mutating func assignedEffect(_ node: SyntaxNode, in scope: LocalScope) {
        guard let word = node.ownTokens.first else { return }
        let written = effectWords(of: node)
        guard !Self.isOptionalTry(node), let call = node.node(.callExpression), let calleeNode = call.nodes.first,
              let run = statementCallee(calleeNode, in: scope), !(finishesLater(run) && written.awaits) else {
            reportLater(Self.isOptionalTry(node) ? "`try?`"
                        : "an effect that finishes later outside the shapes of 8.11.3", at: span(word))
            readNames(in: node, in: scope)
            return
        }
        reportAwaitMismatch(at: calleeNode, finishesLater: finishesLater(run), written: written)
        runArguments(run, call.node(.arguments), at: calleeNode, in: scope)
    }

    /// `x = E` (8.11.2), where `E` runs an action or an effect: one that finishes later without `await` is N1206,
    /// and one that finishes at once gives no value, which no state accepts (N0401).
    private mutating func assignedCall(_ call: SyntaxNode, at callee: SyntaxNode, in scope: LocalScope) {
        guard let run = statementCallee(callee, in: scope) else { return }
        if finishesLater(run) {
            reportAwaitMismatch(at: callee, finishesLater: true, written: .none)
        } else {
            report(.typeMismatch, at: call.span, rule: "8.11.3", "This gives no value to assign.")
        }
        runArguments(run, call.node(.arguments), at: callee, in: scope)
    }

    /// N0417 at a constant an assignment writes to a state, outside its bounds (8.5.3), found at step 5.
    private mutating func boundsOfAssignment(_ typed: Typed, at node: SyntaxNode, to symbol: Symbol) {
        let bounds: Bounds? = switch symbol.resolution {
        case .appState(let name): context.signatures.appStateBounds[name]
        case .state(let name): stateBounds[name]
        default: nil
        }
        guard typed.isConstant, let bounds, !bounds.admits(node, in: tree) else { return }
        report(.valueOutOfRange, at: node.span, rule: "8.5.3", step: .intermediateRepresentation,
               "The state holds values \(bounds.written); this is outside them.")
    }

    // MARK: - do, catch and finally

    /// `do`, `catch` and `finally` (8.11.3). The `do` block's statements before its effect lower into the `do`'s
    /// list; those after it into the effect's `then`, where the result names outside read another effect's value;
    /// and the `catch` and `finally` blocks into lists one level deeper too, where in the `catch` block the `catch`
    /// names outside read another effect's error. A `do` with no effect that finishes later is D32 at the `do`, an
    /// empty `catch` block D42 at the `catch`, and an empty `finally` block N0403 at its `{`.
    private mutating func doStatement(_ node: SyntaxNode, at place: ActionPlace, in scope: LocalScope) {
        let blocks = node.nodes.filter { $0.kind == .block }
        guard let body = blocks.first?.nodes, let word = node.ownTokens.first else { return }
        guard let effect = doEffect(in: body) else {
            reportLater("a `do` with no effect that finishes later", at: span(word))
            readNames(in: node, in: scope)
            return
        }
        let inDo = ActionPlace(allowsLaterEffect: false, depth: place.depth)
        statements(Array(body[..<effect]), at: inDo, opensList: false, in: scope)
        let checked = actionStatement(body[effect], at: ActionPlace(allowsLaterEffect: true, depth: place.depth),
                                      in: scope)
        var then = scope
        then.effectNames.passEffect()
        if let symbol = checked.introduced { then = introducingResult(symbol, into: then) }
        let after = Array(body[(effect + 1)...])
        statements(after, at: place.nested, opensList: true, in: then)
        reportUnread(checked.introduced.map { [$0] } ?? [], readIn: after)
        var unproven = scope
        unproven.proven = []
        if blocks.count > 1, let catchWord = node.ownTokens.first(where: { text($0) == "catch" }) {
            catchBlock(blocks[1], after: catchWord, of: node, at: place.nested, in: unproven)
        }
        if blocks.count > 2, holdsStatements(blocks[2]) {
            statements(blocks[2].nodes, at: place.nested, opensList: true, in: unproven)
        }
    }

    /// The `catch` block `block` after the word `catchWord` of the `do` statement `node`: its name, if it has one,
    /// is the error, and must be read (8.4.5). An empty one is D42 at the `catch`, its name with it.
    private mutating func catchBlock(
        _ block: SyntaxNode, after catchWord: Token, of node: SyntaxNode, at place: ActionPlace, in scope: LocalScope
    ) {
        guard !block.nodes.isEmpty else {
            reportLater("an empty `catch` block", at: span(catchWord))
            return
        }
        var scope = scope
        scope.effectNames.enterCatch()
        var caught: [Symbol] = []
        if let name = Self.tokenAfter(catchWord, in: node), name.kind == .name {
            let symbol = Symbol(text(name), .catchName, type: .error, at: span(name), mustBeRead: true)
            caught = [symbol]
            scope = introducing(caught, into: scope)
            scope.effectNames.addCatch(at: span(name).start)
        }
        statements(block.nodes, at: place, opensList: true, in: scope)
        reportUnread(caught, readIn: block.nodes)
    }

    /// The token that comes right after `token` among the children of `node`, or nil when a node or nothing does.
    private static func tokenAfter(_ token: Token, in node: SyntaxNode) -> Token? {
        let children = node.children
        guard let index = children.firstIndex(where: {
            if case .token(let child) = $0 { child.range == token.range } else { false }
        }), children.indices.contains(index + 1), case .token(let next) = children[index + 1] else { return nil }
        return next
    }

    // MARK: - if

    /// An action's `if` (8.11.3): its condition a `bool`, and its block, which sees what the condition proves and
    /// runs whole. A block that writes, by an action before its last, a state its condition reads is D33 at the
    /// `if`; an empty one is N0403 at its `{`; and `else` is D30.
    private mutating func actionIf(_ node: SyntaxNode, at place: ActionPlace, in scope: LocalScope) {
        guard let condition = node.nodes.first, let word = node.ownTokens.first else { return }
        let block = node.node(.block)
        if let elseWord = node.ownTokens.first(where: { text($0) == "else" }) {
            reportLater("`else` in an action", at: span(elseWord))
            for branch in node.nodes.dropFirst(2) { readNames(in: branch, in: scope) }
        }
        if let block, writesItsCondition(condition, block) {
            reportLater("an action `if` whose block writes, before its last action, a state its condition reads",
                        at: span(word))
            readNames(in: condition, in: scope)
            readNames(in: block, in: scope)
            return
        }
        let decided = deciding(scope, by: self.place(condition, as: .bool, in: scope), at: condition)
        guard let block, holdsStatements(block) else { return }
        statements(block.nodes, at: place.condition, opensList: false, in: decided.proving(tests(condition)))
    }

    /// Whether an action `if`'s block writes, by an action it lowers to before its last, a state its condition reads
    /// (D33): directly, or through the actions it runs and their `then`, `catch` and `finally`. Lowering repeats the
    /// condition on each action (9.8), so a later one would read the new value.
    private func writesItsCondition(_ condition: SyntaxNode, _ block: SyntaxNode) -> Bool {
        let read = statesRead(by: condition)
        guard !read.isEmpty else { return false }
        return loweredActions(of: block.nodes).dropLast().contains { !$0.writes.isDisjoint(with: read) }
    }
}
