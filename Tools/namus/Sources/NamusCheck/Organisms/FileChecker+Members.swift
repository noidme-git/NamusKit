import NamusSyntax

// Declarations and their members (spec 8.4.1, 8.5.3, 8.5.7, 8.8): each declaration's scope, each state's type,
// refinement and initial value, each property's value, and the blocks of actions, handlers, alerts and regions.

extension FileChecker {
    /// The head words of the declarations a later revision defines (D2, D4 to D7).
    private static let laterDeclarations: [DeclarationKind: String] = [
        .package: "the `package` declaration", .test: "`test` declarations", .function: "`func` declarations",
        .model: "`model` declarations", .prompt: "`prompt` declarations"
    ]

    /// The members a later revision defines (D10, D11, D13 to D16), by kind.
    private static let laterMembers: [MemberKind: String] = [
        .derived: "`derived`", .event: "`event`", .preview: "`preview`", .uses: "the clause `uses`",
        .may: "the clause `may`", .must: "the clause `must`", .never: "the clause `never`", .example: "`example`",
        .says: "`says`", .gen: "`gen` regions"
    ]

    /// Checks one declaration's body.
    mutating func checkDeclaration(_ node: SyntaxNode) {
        guard let kind = DeclarationKind(node.kind) else { return }
        if let word = node.publicWord(in: tree) { reportLater("`public`", at: span(word)) }
        if let later = Self.laterDeclarations[kind] {
            let head = node.ownTokens.first { text($0) != "public" }
            reportLater(later, at: head.map(span) ?? node.span)
            return
        }
        declaration = [:]
        declarationKind = kind
        declarationName = node.declaredName(in: tree).map(text)
        stateBounds = [:]
        actionFacts = [:]
        personsActions = PersonsActions()
        decisions = DecisionGraph()
        sensitiveRequests = []
        actionPlacements = ActionPlacements(of: node, in: tree)
        switch kind {
        case .screen, .component: body(of: node, kind)
        case .app: manifest(node)
        case .endpoint: endpoint(node)
        default: break
        }
    }

    // MARK: - Screens and components

    /// The events of a screen, which its `on` handlers take (8.8.2): a pull to `refresh` is a person's own action
    /// (0.1 §8).
    private static let screenEvents = [
        Vocabulary.Event("appear", isPersonsAction: false), Vocabulary.Event("disappear", isPersonsAction: false),
        Vocabulary.Event("refresh", isPersonsAction: true)
    ]

    /// The members a component has only in a later revision (D12).
    private static let laterComponentMembers: Set<MemberKind> = [.state, .source, .action, .alert, .handler]

    /// A screen's or a component's scope and members: first the names every member sees, then each member. Its view
    /// statements are its root view, which holds one view: none is N0403 at its name (8.8.2, 8.8.3, 8.10.2).
    private mutating func body(of node: SyntaxNode, _ kind: DeclarationKind) {
        guard let nameToken = node.declaredName(in: tree) else { return }
        let members = self.members(of: node, kind)
        declare((context.signatures.parameters[text(nameToken)] ?? [])
            + members.compactMap { memberSymbol($0.node, $0.kind) })
        let actions = members.filter { $0.kind == .action }.compactMap { member in
            member.node.ownTokens.first { $0.kind == .name && !Self.memberWords.contains(text($0)) }
                .map { (name: text($0), block: member.node.node(.block)) }
        }
        actionFacts = actionFacts(of: actions)
        actionCycles(of: actions)
        let scope = LocalScope()
        _ = properties(members.filter { $0.kind == .property }.map(\.node), table: PropertyTables.screen,
                       what: "a screen", in: scope)
        for member in members where member.kind == .state || member.kind == .source {
            guard let symbol = declaredSymbol(of: member.node) else { continue }
            stateValue(member.node, symbol, in: scope)
        }
        var events: Set<String> = []
        for member in members {
            if member.kind == .handler {
                handler(member.node, events: Self.screenEvents, of: "the screen", seen: &events, in: scope)
            } else {
                self.member(member.node, member.kind, in: scope)
            }
        }
        oneView(members.filter { $0.kind == .view }.map(\.node), opening: span(nameToken),
                missing: "A \(kind == .screen ? "screen" : "component") draws its root view, and this one has none. "
                    + "Write the view it draws among its members, such as `Text(\"…\")`.")
        reportCapabilitiesOutsidePersonsActions()
        settleDecisions(of: kind)
    }

    /// The members of a screen or a component that this revision defines, with their kinds; each other one is
    /// N1901 (D10 to D16).
    private mutating func members(of node: SyntaxNode, _ kind: DeclarationKind)
    -> [(node: SyntaxNode, kind: MemberKind)] {
        var members: [(node: SyntaxNode, kind: MemberKind)] = []
        for member in node.node(.memberBlock)?.nodes ?? [] {
            guard let memberKind = MemberTable.kind(of: member, in: tree) else { continue }
            let later = Self.laterMembers[memberKind] ?? (kind == .component
                && Self.laterComponentMembers.contains(memberKind) ? "this member in a component" : nil)
            if let later {
                if let first = member.tokens.first { reportLater(later, at: span(first)) }
                continue
            }
            members.append((member, memberKind))
        }
        return members
    }

    /// The symbol a `state` or `source` member put in the declaration's scope, or nil when another took its name.
    func declaredSymbol(of member: SyntaxNode) -> Symbol? {
        guard let name = member.ownTokens.first(where: { $0.kind == .name && !Self.memberWords.contains(text($0)) }),
              let symbol = declaration[text(name)], symbol.declaredAt == span(name) else { return nil }
        return symbol
    }

    /// One member of a screen or a component, other than a state's or a source's value.
    private mutating func member(_ member: SyntaxNode, _ kind: MemberKind, in scope: LocalScope) {
        switch kind {
        case .action:
            if let first = member.node(.parameters)?.nodes.first {
                reportLater("an action with parameters", at: first.span)
            }
            guard let name = member.ownTokens.first(where: { $0.kind == .name && !Self.memberWords.contains(text($0)) })
            else { return }
            var scope = scope
            scope.owner = .action(text(name))
            actionBlock(member.node(.block), runFrom: .action(text(name)), in: scope)
        case .alert: alert(member, in: scope)
        case .bottom:
            viewBlock(member.node(.block), in: scope)
            oneView(in: member.node(.block))
        case .toolbar: toolbarBlock(member.node(.block), in: scope)
        case .view: view(member, in: scope)
        default: break
        }
    }

    /// The words that open a member before its name.
    private static let memberWords: Set<String> = ["persist", "state", "source", "action", "alert"]

    /// The symbol a member puts in its declaration's scope, with its type.
    private mutating func memberSymbol(_ member: SyntaxNode, _ kind: MemberKind) -> Symbol? {
        guard let name = member.ownTokens.first(where: { $0.kind == .name && !Self.memberWords.contains(text($0)) })
        else { return nil }
        let resolution: Resolution
        var type: StaticType?
        var sensitivity = Sensitivity.plain
        switch kind {
        case .state:
            resolution = .state(text(name))
            type = member.node(.typeSpec).flatMap { spec in
                context.types.resolveSpec(spec, in: tree, marking: .required, allowsRefinement: true,
                                          into: &findings, model: &model)
            }
            if member.node(.typeSpec).flatMap({ Mark(of: $0, in: tree) }) == .sensitive { sensitivity = .carried }
        case .source:
            resolution = .source(text(name))
            type = sourceType(of: member)
        case .action: resolution = .action(text(name))
        case .alert: resolution = .alert(text(name))
        default: return nil
        }
        return Symbol(text(name), resolution, type: type, at: span(name), sensitivity: sensitivity)
    }

    /// The type of the source `member` (8.8.6): `loadable<T>`, with `T` the result type of the endpoint its value
    /// calls. The type may be written, and a written type MUST be that one: another is N0401 at the type. With no
    /// endpoint to read, the written type stands.
    private mutating func sourceType(of member: SyntaxNode) -> StaticType? {
        let spec = member.node(.typeSpec)
        let written = spec.flatMap { spec in
            context.types.resolveSpec(spec, in: tree, marking: .refused, allowsLoadable: true,
                                      into: &findings, model: &model)
        }
        guard let value = member.nodes.last, value.kind == .callExpression, let callee = value.nodes.first,
              let names = Self.names(of: callee)?.map(text), names.count == 2,
              let result = context.signatures.endpoints[names[0]]?[names[1]]?.result else { return written }
        let given = StaticType.loadable(result)
        if let written, written != given, let typeNode = spec?.nodes.first {
            report(.typeMismatch, at: typeNode.span, rule: "8.8.6", "The endpoint gives `\(Self.written(result))`, "
                   + "so the source's type is `\(Self.written(given))`. Leave the type out.")
        }
        return given
    }

    /// Puts `symbols` in the declaration's scope: N0318 for a name given twice, N1103 for one that hides a name of
    /// the language, the vocabulary or the project (8.4.4).
    mutating func declare(_ symbols: [Symbol]) {
        declaration = [:]
        for symbol in symbols {
            guard let span = symbol.declaredAt else { continue }
            if declaration[symbol.name] != nil {
                report(.duplicateName, at: span, rule: "8.4.4", found: symbol.name,
                       "The declaration has `\(symbol.name)` already.")
                continue
            }
            if let hidden = hidden(symbol.name, in: LocalScope()) {
                report(.shadowedName, at: span, rule: "8.4.4", found: symbol.name,
                       "`\(symbol.name)` hides \(hidden), which is visible here. Choose another name.")
            }
            declaration[symbol.name] = symbol
        }
    }

    /// A state's refinement and initial value, or a source's value.
    mutating func stateValue(_ member: SyntaxNode, _ symbol: Symbol, in scope: LocalScope) {
        let value = member.nodes.last.flatMap { $0.kind == .typeSpec ? nil : $0 }
        if case .source = symbol.resolution {
            if let value, sourceValue(value, of: symbol.name, in: scope) {
                declaration[symbol.name]?.sensitivity.statuses = [symbol.name]
            }
            return
        }
        let bounds = member.node(.typeSpec)?.node(.refinement).flatMap { refinement($0, of: symbol.type) }
        if let bounds { stateBounds[symbol.name] = bounds }
        guard let value, let type = symbol.type, let typed = self.value(value, expecting: type, in: scope) else {
            return
        }
        guard typed.isConstant else {
            report(.constantRequired, at: value.span, rule: "8.5.7", "A state's initial value is a constant: a "
                   + "literal, a case, or a list of them.")
            return
        }
        guard accept(typed, at: value, as: type, in: scope) else { return }
        if let bounds, !bounds.admits(value, in: tree) {
            report(.valueOutOfRange, at: value.span, rule: "8.5.3", step: .intermediateRepresentation,
                   "The initial value is outside the state's bounds, \(bounds.written).")
        }
    }

    /// A state's refinement (8.5.3): its bounds, or nil when it holds none; what is wrong with it is reported.
    private mutating func refinement(_ node: SyntaxNode, of type: StaticType?) -> Bounds? {
        switch Bounds.reading(node, of: type, in: tree) {
        case .success(let bounds)?:
            return bounds
        case .failure(let problem)?:
            report(problem.code, at: problem.span, rule: "8.5.3", step: problem.step, problem.message)
            return nil
        case nil:
            return nil
        }
    }

    /// The value of the source `source`: a call of a source endpoint (8.8.6); a call of any other kind is N1107 at
    /// the callee. Whether the source is sensitive (8.6; 0.1 §4): its endpoint's result is marked `sensitive`, and
    /// only then. A source that sends a sensitive value reads a sensitive result, so with the result marked `plain`
    /// each sensitive argument is N0505.
    private mutating func sourceValue(_ node: SyntaxNode, of source: String, in scope: LocalScope) -> Bool {
        guard node.kind == .callExpression, let calleeNode = node.nodes.first else {
            _ = value(node, in: scope)
            return false
        }
        guard case .endpoint(let library, let name)? = callee(calleeNode, at: .sourceValue, in: scope),
              let endpoint = context.signatures.endpoints[library]?[name] else { return false }
        guard endpoint.isSourceEndpoint else {
            report(.wrongCallee, at: calleeNode.span, rule: "8.8.6", "A source reads a source endpoint: one with "
                   + "`backend` and `.get`, a provider, a socket or bundled content.")
            return false
        }
        if context.signatures.takesSensitiveValues(endpoint) { sensitiveRequests.insert(source) }
        if let bundled = endpoint.bundled { bundledReads.insert(bundled) }
        let arguments = node.node(.arguments)
        var parameters = parameters(of: endpoint)
        if !endpoint.isResultSensitive {
            for index in parameters.indices where parameters[index].sink == .open {
                parameters[index].sink = .plainResult("`\(library).\(name)`")
            }
        }
        let enclosing = reading
        reading = .plain
        checkArguments(arguments, of: parameters, forAtomOrComponent: false,
                       closing: arguments?.ownTokens.last.map(span) ?? calleeNode.span, in: scope)
        reading = enclosing.joined(reading)
        return endpoint.isResultSensitive
    }

    /// An alert (8.8.2): its properties, `title` required, and one or more buttons, each with its actions. An alert
    /// with no button is N0403 at its name, an error of step 3: lowering would leave out its `buttons`, which 0.1
    /// requires. More than four is N0110 at the fifth, a count of step 5 (8.12).
    private mutating func alert(_ node: SyntaxNode, in scope: LocalScope) {
        let items = node.node(.alertBlock)?.nodes ?? []
        let given = properties(items, table: PropertyTables.alert, what: "an alert", in: scope)
        let buttons = items.filter { $0.kind == .alertButton }
        let name = node.ownTokens.first { $0.kind == .name && text($0) != "alert" }
        var buttonScope = scope
        if let name { buttonScope.owner = .alert(text(name)) }
        for button in buttons {
            if let title = button.ownTokens.first(where: { $0.kind == .stringLiteral }) {
                buttonTitle(title, of: button, in: scope)
            }
            actionBlock(button.node(.block), runFrom: .event(isPersonsAction: true), in: buttonScope)
        }
        guard let name else { return }
        requireProperties(PropertyTables.alert.required, of: given, at: span(name), rule: "8.8.2", what: "the alert")
        if buttons.isEmpty {
            report(.missingProperty, at: span(name), rule: "8.8.2", found: "button",
                   "An alert has one or more buttons. Add `button \"OK\"`.")
        } else if buttons.count > 4, let fifth = buttons[4].tokens.first {
            report(.outOfRange, at: span(fifth), rule: "8.12", step: .intermediateRepresentation,
                   "An alert has at most four buttons.")
        }
    }
}
