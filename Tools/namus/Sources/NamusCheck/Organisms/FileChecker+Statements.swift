import NamusSyntax

// Action statements (spec 8.11): each name bound and each value typed; an effect stands only as a statement.

extension FileChecker {
    /// Checks a block of action statements in `scope`; a `let` result's name is visible to the end of the block.
    mutating func actionBlock(_ block: SyntaxNode?, in scope: LocalScope) {
        guard let block else { return }
        var scope = scope
        scope.isAction = true
        var introduced: [Symbol] = []
        for statement in block.nodes {
            if let symbol = actionStatement(statement, in: scope) {
                scope = introducing([symbol], into: scope)
                introduced.append(symbol)
            }
        }
        reportUnread(introduced)
    }

    /// Checks one action statement; gives the name a `let` introduces.
    private mutating func actionStatement(_ node: SyntaxNode, in scope: LocalScope) -> Symbol? {
        switch node.kind {
        case .expressionStatement:
            expressionStatement(node, in: scope)
        case .effectCall:
            _ = effect(node, in: scope)
        case .letStatement:
            return letStatement(node, in: scope)
        case .doStatement:
            doStatement(node, in: scope)
        case .ifStatement:
            actionIf(node, in: scope)
        case .forStatement, .matchStatement, .returnStatement:
            if let word = node.tokens.first {
                reportLater("`\(text(word))` in an action", at: span(word))
            }
        default:
            break
        }
        return nil
    }

    /// An assignment `x = e`, or a call statement `a()`.
    private mutating func expressionStatement(_ node: SyntaxNode, in scope: LocalScope) {
        let parts = node.nodes
        guard let target = parts.first else { return }
        guard node.ownTokens.contains(where: { $0.kind == .punctuator(.equals) }), parts.count == 2 else {
            if target.kind == .callExpression { callStatement(target, in: scope) }
            return
        }
        guard let names = Self.names(of: target), let symbol = written(names, at: target, in: scope) else { return }
        model.resolutions[CheckedModel.NodeID(target, in: tree)] = symbol.resolution
        let value = parts[1]
        let type = value.kind == .effectCall ? effect(value, in: scope) : nil
        guard value.kind != .effectCall else { _ = type; return }
        guard let stateType = symbol.type, let typed = place(value, as: stateType, in: scope) else { return }
        boundsOfAssignment(typed, at: value, to: symbol)
    }

    /// What the left side `names` of an assignment names (8.4.2): a name, or `app.` and a state of the manifest. A
    /// field of a state is D34.
    private mutating func written(_ names: [Token], at target: SyntaxNode, in scope: LocalScope) -> Symbol? {
        let first = text(names[0])
        if names.count == 2, first == Root.app.rawValue, lookup(first, in: scope) == nil {
            let field = text(names[1])
            guard memberMeaning(of: .namespace(.root(first)), field, at: span(names[1]), baseSpan: span(names[0]),
                                in: scope) != nil else { return nil }
            return context.signatures.appStates.first { $0.name == field }
        }
        guard names.count == 1 else {
            reportLater("assigning a field of a state", at: target.span)
            return nil
        }
        guard let symbol = lookup(first, in: scope) else {
            _ = nameMeaning(first, at: span(names[0]), in: scope)
            return nil
        }
        return symbol
    }

    /// A call statement: an action, or an effect that finishes at once (8.11.2); anything else is N1107.
    private mutating func callStatement(_ node: SyntaxNode, in scope: LocalScope) {
        guard let calleeNode = node.nodes.first else { return }
        let arguments = node.node(.arguments)
        switch callee(calleeNode, at: .statement, in: scope) {
        case .action?:
            if let first = arguments?.nodes.first(where: { $0.kind == .argument }) {
                reportLater("an action call with arguments", at: first.span)
            }
        case .effect(let name)?:
            effectArguments(name, arguments, at: calleeNode, in: scope)
        case .endpoint(let library, let name)?:
            endpointCall(library, name, arguments, at: calleeNode, in: scope)
        case .function?, .value?, .typeName?:
            report(.wrongCallee, at: calleeNode.span, rule: "8.4.1", "This isn't an action or an effect: a function "
                   + "as a statement does nothing, and a value can't be run.")
        case nil:
            break
        }
    }

    /// An effect call `try await E` (8.11.2): its arguments checked, and its result.
    mutating func effect(_ node: SyntaxNode, in scope: LocalScope) -> StaticType? {
        guard let call = node.nodes.first(where: { $0.kind == .callExpression }), let calleeNode = call.nodes.first
        else { return nil }
        let arguments = call.node(.arguments)
        switch callee(calleeNode, at: .statement, in: scope) {
        case .effect(let name)?:
            return effectArguments(name, arguments, at: calleeNode, in: scope)
        case .endpoint(let library, let name)?:
            return endpointCall(library, name, arguments, at: calleeNode, in: scope)
        case .action?:
            return nil
        case .function?, .value?, .typeName?:
            report(.wrongCallee, at: calleeNode.span, rule: "8.5.6", "This isn't an effect, and can't be run.")
            return nil
        case nil:
            return nil
        }
    }

    /// A call of an endpoint: an effect when it has a `backend`, and N1107 otherwise (8.5.6).
    @discardableResult
    private mutating func endpointCall(
        _ library: String, _ name: String, _ arguments: SyntaxNode?, at callee: SyntaxNode, in scope: LocalScope
    ) -> StaticType? {
        guard let endpoint = context.signatures.endpoints[library]?[name] else { return nil }
        guard endpoint.hasBackend else {
            report(.wrongCallee, at: callee.span, rule: "8.5.6", "An endpoint without a `backend` isn't an effect.")
            return nil
        }
        checkArguments(arguments, of: endpoint.parameters.map(Self.labelled), forAtomOrComponent: false,
                       closing: arguments?.ownTokens.last.map(span) ?? callee.span, in: scope)
        return endpoint.result
    }

    /// The arguments of the effect `name` (8.11.2), and its result.
    @discardableResult
    private mutating func effectArguments(
        _ name: String, _ arguments: SyntaxNode?, at callee: SyntaxNode, in scope: LocalScope
    ) -> StaticType? {
        let parts = name.split(separator: ".").map(String.init)
        let values = arguments?.nodes.filter { $0.kind == .argument } ?? []
        guard let area = EffectArea(rawValue: parts[0]), let effect = Effects.byArea[area]?[parts[1]] else {
            let capability = context.vocabulary.capabilities.first { $0.name == name }
            let parameters = capability?.parameters.map {
                CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: $0.isRequired,
                              input: $0.input)
            } ?? []
            checkArguments(arguments, of: parameters, forAtomOrComponent: false,
                           closing: arguments?.ownTokens.last.map(span) ?? callee.span, in: scope)
            return capability?.result
        }
        let first = values.first?.nodes.first
        switch effect.arguments {
        case .screenCall:
            if let first { screenCall(first, in: scope) }
            for argument in values.dropFirst() {
                if let node = argument.nodes.first { place(node, as: .builtInEnumeration(.presentStyle), in: scope) }
            }
        case .tab: if let first { place(first, as: .entries(.tab), in: scope) }
        case .link: if let first { place(first, as: .entries(.link), in: scope) }
        case .state, .alert, .source:
            if let first { memberArgument(first, effect.arguments, in: scope) }
        case .share:
            for argument in values { _ = argument.nodes.first.map { value($0, in: scope) } }
        case .themeID, .permission:
            if let first { place(first, as: .string, in: scope) }
        case .none:
            break
        }
        return effect.result
    }

    /// The argument of `state.reset`, `alert.show`, `data.reload` or `data.loadMore`: a member of the declaration.
    private mutating func memberArgument(_ node: SyntaxNode, _ kind: Effects.Arguments, in scope: LocalScope) {
        guard node.kind == .nameExpression, let token = node.tokens.first else {
            _ = value(node, in: scope)
            return
        }
        let name = text(token)
        let members = declaration.values.filter { symbol in
            switch (kind, symbol.resolution) {
            case (.state, .state), (.alert, .alert), (.source, .source): true
            default: false
            }
        }
        if members.contains(where: { $0.name == name }) {
            _ = lookup(name, in: scope)
            return
        }
        let code: DiagnosticCode = kind == .alert ? .unknownAlert : kind == .source ? .unknownSource : .unknownState
        let what = kind == .alert ? "among the screen's alerts" : kind == .source ? "among the screen's sources"
            : "among the states here"
        reportUnknown(code, name, at: span(token), among: members.map(\.name), what)
    }

    /// `let n = try await E`: a result name, which must be read (8.4.5); `let` of an expression is D31.
    private mutating func letStatement(_ node: SyntaxNode, in scope: LocalScope) -> Symbol? {
        guard let name = node.ownTokens.first(where: { $0.kind == .name && text($0) != "let" }),
              let value = node.nodes.last else { return nil }
        guard value.kind == .effectCall else {
            if let word = node.tokens.first { reportLater("a `let` of an expression in an action", at: span(word)) }
            return nil
        }
        let type = effect(value, in: scope)
        return Symbol(text(name), .local(text(name)), type: type, at: span(name), mustBeRead: true)
    }

    /// `do`, `catch` and `finally` (8.11.3): the `catch` name must be read (8.4.5).
    private mutating func doStatement(_ node: SyntaxNode, in scope: LocalScope) {
        let blocks = node.nodes.filter { $0.kind == .block }
        var unproven = scope
        unproven.proven = []
        actionBlock(blocks.first, in: scope)
        let own = node.ownTokens
        guard let catchIndex = own.firstIndex(where: { text($0) == "catch" }) else {
            if blocks.count > 1 { actionBlock(blocks[1], in: unproven) }
            return
        }
        var catchScope = unproven
        var caught: [Symbol] = []
        if let name = Self.tokenAfter(own[catchIndex], in: node), name.kind == .name {
            let symbol = Symbol(text(name), .local(text(name)), type: .error, at: span(name),
                                mustBeRead: true)
            caught = [symbol]
            catchScope = introducing(caught, into: catchScope)
        }
        if blocks.count > 1 { actionBlock(blocks[1], in: catchScope) }
        reportUnread(caught)
        if blocks.count > 2 { actionBlock(blocks[2], in: unproven) }
    }

    /// The token that comes right after `token` among the children of `node`, or nil when a node or nothing does.
    private static func tokenAfter(_ token: Token, in node: SyntaxNode) -> Token? {
        let children = node.children
        guard let index = children.firstIndex(where: {
            if case .token(let child) = $0 { child.range == token.range } else { false }
        }), children.indices.contains(index + 1), case .token(let next) = children[index + 1] else { return nil }
        return next
    }

    /// An action's `if`: its block sees what the condition proves; `else` is D30.
    private mutating func actionIf(_ node: SyntaxNode, in scope: LocalScope) {
        guard let condition = node.nodes.first else { return }
        _ = place(condition, as: .bool, in: scope)
        actionBlock(node.node(.block), in: scope.proving(tests(condition)))
        if let elseWord = node.ownTokens.first(where: { text($0) == "else" }) {
            reportLater("`else` in an action", at: span(elseWord))
        }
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

    /// A parameter of a declaration, matched by its label.
    static func labelled(_ symbol: Symbol) -> CallParameter {
        CallParameter(name: symbol.name, type: symbol.type, isPositional: false, isRequired: true, input: .value)
    }
}
