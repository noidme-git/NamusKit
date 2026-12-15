import NamusSyntax

// What action statements do, read from their syntax for the rules of 8.11.3 that look past one statement: what a call
// runs, what each action does, the actions an `if`'s block lowers to (9.8), the states a condition reads, which
// statement waits, and the effect of a `do`.

/// What a call statement runs (spec 8.11.2).
enum CallRun: Hashable, Sendable {
    /// An action of the declaration, by name.
    case action(String)
    /// A built-in effect or a capability, by its name, such as `navigate.back`.
    case effect(String)
    /// An endpoint with a `backend`.
    case endpoint(library: String, name: String)
}

extension FileChecker {
    /// What each action member of the declaration does (8.11.3), through the actions it runs too, from the action
    /// members `actions`, each its name and its block.
    func actionFacts(of actions: [(name: String, block: SyntaxNode?)]) -> [String: ActionFacts] {
        var own: [String: ActionFacts] = [:]
        for action in actions where own[action.name] == nil {
            own[action.name] = facts(of: action.block?.nodes ?? [])
        }
        return ActionFacts.closing(own)
    }

    /// N0602 for each cycle of actions that call one another, found at step 5 (8.12): at the call of the cycle whose
    /// span comes first. An action that calls itself is a cycle of one call. `actions` are the action members, each
    /// its name and its block.
    mutating func actionCycles(of actions: [(name: String, block: SyntaxNode?)]) {
        var calls: [String: [ActionCall]] = [:]
        for action in actions where calls[action.name] == nil {
            calls[action.name] = actionCalls(in: action.block?.nodes ?? [])
        }
        let reached = Dictionary(uniqueKeysWithValues: calls.keys.map { ($0, Self.reached(from: $0, calls)) })
        var reported: Set<String> = []
        for name in calls.keys.sorted() where reached[name]?.contains(name) == true && !reported.contains(name) {
            let cycle = reached[name, default: []].filter { reached[$0]?.contains(name) == true }
            reported.formUnion(cycle)
            let first = cycle.flatMap { calls[$0, default: []] }.filter { cycle.contains($0.callee) }
                .min { $0.span.start < $1.span.start }
            guard let first else { continue }
            report(.runCycle, at: first.span, rule: "8.12", found: first.callee, step: .intermediateRepresentation,
                   "These actions call one another in a cycle, which never ends. Break the cycle.")
        }
    }

    /// A call of an action, in the block of another: the callee's name, and the call's span.
    struct ActionCall {
        /// The action called.
        let callee: String
        /// The call's span.
        let span: SourceSpan
    }

    /// The calls of actions among the statements `nodes`, at any depth that ``facts(of:)`` reads.
    private func actionCalls(in nodes: [SyntaxNode]) -> [ActionCall] {
        var calls: [ActionCall] = []
        var pending = nodes
        while let node = pending.popLast() {
            switch node.kind {
            case .expressionStatement, .effectCall, .letStatement:
                if let call = Self.call(of: node), case .action(let name)? = runs(call) {
                    calls.append(ActionCall(callee: name, span: call.span))
                }
            case .ifStatement:
                pending += node.node(.block)?.nodes ?? []
            case .doStatement:
                pending += node.nodes.filter { $0.kind == .block }.flatMap(\.nodes)
            default:
                break
            }
        }
        return calls
    }

    /// The actions that `start` runs, directly or through others.
    private static func reached(from start: String, _ calls: [String: [ActionCall]]) -> Set<String> {
        var reached: Set<String> = []
        var pending = calls[start, default: []].map(\.callee)
        while let next = pending.popLast() {
            guard reached.insert(next).inserted else { continue }
            pending += calls[next, default: []].map(\.callee)
        }
        return reached
    }

    /// What the statements `nodes` do themselves, at any depth: whether one calls an effect that finishes later, the
    /// states they write, and the actions they run. An `else` branch, a `for` and a `match` are chapter 10's, and do
    /// nothing here.
    func facts(of nodes: [SyntaxNode]) -> ActionFacts {
        var facts = ActionFacts()
        var pending = nodes
        while let node = pending.popLast() {
            switch node.kind {
            case .expressionStatement, .effectCall, .letStatement:
                if let state = writtenState(by: node) { facts.writes.insert(state) }
                if let call = Self.call(of: node) { facts.formUnion(self.facts(ofCall: call)) }
            case .ifStatement:
                pending += node.node(.block)?.nodes ?? []
            case .doStatement:
                pending += node.nodes.filter { $0.kind == .block }.flatMap(\.nodes)
            default:
                break
            }
        }
        return facts
    }

    /// What the call `call` does itself: an action it runs, the state `state.reset` writes, or whether its effect
    /// finishes later.
    private func facts(ofCall call: SyntaxNode) -> ActionFacts {
        switch runs(call) {
        case .action(let name)?:
            return ActionFacts(runs: [name])
        case .effect("state.reset")?:
            let argument = call.node(.arguments)?.nodes.first { $0.kind == .argument }?.nodes.first
            guard let argument, argument.kind == .nameExpression, let token = argument.tokens.first,
                  case .state? = declaration[text(token)]?.resolution else { return ActionFacts() }
            return ActionFacts(writes: [text(token)])
        case let run?:
            return ActionFacts(waits: finishesLater(run))
        case nil:
            return ActionFacts()
        }
    }

    /// The actions the statements `nodes` of an action `if`'s block lower to (9.8), each with what it does: an `if`
    /// gives its block's, and a `do` gives its block's before its effect, then one for the effect, which does what
    /// its `then`, `catch` and `finally` do too. An action that runs another does what that one does.
    func loweredActions(of nodes: [SyntaxNode]) -> [ActionFacts] {
        var actions: [ActionFacts] = []
        for node in nodes {
            switch node.kind {
            case .expressionStatement, .effectCall, .letStatement:
                actions.append(throughRuns(facts(of: [node])))
            case .ifStatement:
                actions += loweredActions(of: node.node(.block)?.nodes ?? [])
            case .doStatement:
                let blocks = node.nodes.filter { $0.kind == .block }
                let body = blocks.first?.nodes ?? []
                let effect = doEffect(in: body) ?? body.count
                actions += loweredActions(of: Array(body[..<effect]))
                actions.append(throughRuns(facts(of: Array(body[effect...]) + blocks.dropFirst().flatMap(\.nodes))))
            default:
                break
            }
        }
        return actions
    }

    /// `own`, with what the actions it runs do.
    private func throughRuns(_ own: ActionFacts) -> ActionFacts {
        var facts = own
        for run in own.runs {
            if let theirs = actionFacts[run] { facts.formUnion(theirs) }
        }
        return facts
    }

    /// The states the condition `node` reads, by their paths as ``ActionFacts/writes`` holds them.
    func statesRead(by node: SyntaxNode) -> Set<String> {
        Set(pathsRead(in: node).filter { path in
            if path.hasPrefix(Root.app.rawValue + ".") {
                return context.signatures.appStates.contains { Root.app.rawValue + "." + $0.name == path }
            }
            if case .state? = declaration[path]?.resolution { return true }
            return false
        })
    }

    /// Whether the statement `node` waits (8.11.3): a `do`, a call of an action that waits, or an `if` whose block
    /// holds a statement that waits.
    func waits(_ node: SyntaxNode) -> Bool {
        switch node.kind {
        case .doStatement:
            return true
        case .ifStatement:
            return (node.node(.block)?.nodes ?? []).contains { waits($0) }
        case .expressionStatement:
            guard !Self.isAssignment(node), let call = Self.call(of: node), case .action(let name)? = runs(call)
            else { return false }
            return actionFacts[name]?.waits == true
        default:
            return false
        }
    }

    /// The index among a `do` block's statements `nodes` of its effect (8.11.3): the first that calls an effect that
    /// finishes later on its own or as the value of a `let`. Nil when none does, which is D32.
    func doEffect(in nodes: [SyntaxNode]) -> Int? {
        nodes.firstIndex { node in
            guard !Self.isAssignment(node), !Self.isOptionalTry(node), let call = Self.call(of: node),
                  let run = runs(call) else { return false }
            return finishesLater(run)
        }
    }

    /// What the call `call` runs, read from its callee's names without reporting anything; nil for anything else.
    func runs(_ call: SyntaxNode) -> CallRun? {
        guard let callee = call.nodes.first, let names = Self.names(of: callee)?.map(text) else { return nil }
        if names.count == 1 {
            guard case .action? = declaration[names[0]]?.resolution else { return nil }
            return .action(names[0])
        }
        guard names.count == 2 else { return nil }
        let name = names.joined(separator: ".")
        if let area = EffectArea(rawValue: names[0]) {
            return Effects.byArea[area]?[names[1]] == nil ? nil : .effect(name)
        }
        if context.vocabulary.capabilities.contains(where: { $0.name == name }) { return .effect(name) }
        guard context.signatures.endpoints[names[0]]?[names[1]]?.hasBackend == true else { return nil }
        return .endpoint(library: names[0], name: names[1])
    }

    /// Whether what `run` runs finishes later (8.11.2): a built-in effect as its table says, every capability and
    /// endpoint, and no action.
    func finishesLater(_ run: CallRun) -> Bool {
        switch run {
        case .action:
            return false
        case .effect(let name):
            let parts = name.split(separator: ".").map(String.init)
            guard let area = EffectArea(rawValue: parts[0]) else { return true }
            return Effects.byArea[area]?[parts[1]]?.finishesLater ?? false
        case .endpoint:
            return true
        }
    }

    /// The state the statement `node` assigns, by its path, or nil when it assigns none. Assigning a field of a state
    /// writes the state.
    func writtenState(by node: SyntaxNode) -> String? {
        guard node.kind == .expressionStatement, Self.isAssignment(node), let target = node.nodes.first,
              let names = Self.names(of: target)?.map(text) else { return nil }
        if names[0] == Root.app.rawValue, names.count > 1 {
            let path = Root.app.rawValue + "." + names[1]
            return context.signatures.appStates.contains { $0.name == names[1] } ? path : nil
        }
        guard case .state? = declaration[names[0]]?.resolution else { return nil }
        return names[0]
    }

    /// The paths of the names the expressions of `node` read: each name expression's name, `app.` and the field of
    /// a state of the manifest, and the first name of each interpolation, the same way.
    func pathsRead(in node: SyntaxNode) -> [String] {
        var paths: [String] = []
        var pending = [node]
        while let next = pending.popLast() {
            switch next.kind {
            case .nameExpression:
                if let token = next.tokens.first { paths.append(text(token)) }
            case .memberExpression:
                guard let base = next.nodes.first, base.kind == .nameExpression,
                      base.tokens.first.map(text) == Root.app.rawValue,
                      let field = next.ownTokens.last(where: { $0.kind == .name }) else { break }
                paths.append(Root.app.rawValue + "." + text(field))
            default:
                break
            }
            for token in next.ownTokens where token.kind == .stringLiteral || token.kind == .blockStringLiteral {
                for part in tree.value(ofString: token)?.parts ?? [] {
                    guard case .interpolation(let path, _) = part else { continue }
                    let names = path.split { $0 == "." || $0 == "[" }.map(String.init)
                    guard let first = names.first else { continue }
                    paths.append(first == Root.app.rawValue && names.count > 1 ? first + "." + names[1] : first)
                }
            }
            pending += next.nodes
        }
        return paths
    }

    /// Counts as read each name the construct `node` reads (10.1): no rule checks a construct of chapter 10, but its
    /// reads count for 8.4.5.
    mutating func readNames(in node: SyntaxNode, in scope: LocalScope) {
        for path in pathsRead(in: node) {
            _ = lookup(String(path.prefix { $0 != "." }), in: scope)
        }
    }

    /// The call the statement `node` runs: an effect call's, a call statement's, a `let`'s effect call's, or an
    /// assignment's whole right side's; nil for any other statement.
    static func call(of node: SyntaxNode) -> SyntaxNode? {
        let value: SyntaxNode?
        switch node.kind {
        case .effectCall: value = node
        case .letStatement, .expressionStatement: value = node.nodes.last
        default: value = nil
        }
        guard let value else { return nil }
        switch value.kind {
        case .callExpression: return node.kind == .letStatement ? nil : value
        case .effectCall: return value.node(.callExpression)
        default: return nil
        }
    }

    /// Whether the statement `node` assigns: `x = e`.
    static func isAssignment(_ node: SyntaxNode) -> Bool {
        node.kind == .expressionStatement && node.ownTokens.contains { $0.kind == .punctuator(.equals) }
    }

    /// Whether the statement `node` is an effect call written `try?`, or a `let` of one.
    static func isOptionalTry(_ node: SyntaxNode) -> Bool {
        let effect = node.kind == .letStatement ? node.nodes.last : node
        guard let effect, effect.kind == .effectCall else { return false }
        return effect.ownTokens.contains { $0.kind == .punctuator(.questionMark) }
    }
}
