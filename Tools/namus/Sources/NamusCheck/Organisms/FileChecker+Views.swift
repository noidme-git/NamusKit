import NamusSyntax

// Views (spec 8.9, 8.10): each call's callee and arguments, its block's slots and handlers, its modifiers, and the
// names `for` and `match` give.

extension FileChecker {
    /// The names a `for` element can't have in this revision (D28).
    static let laterElementNames: Set<String> = ["data", "error", "index", "it", "params", "result", "screen"]

    /// The parameters of each modifier of 8.9.3.
    static let modifierParameters: [String: [CallParameter]] = {
        func positional(_ name: String, _ type: StaticType, constant: Bool = false) -> CallParameter {
            CallParameter(name: name, type: type, isPositional: true, isRequired: true,
                          input: constant ? .constant : .value)
        }
        func labelled(_ name: String, _ type: StaticType, constant: Bool = false) -> CallParameter {
            CallParameter(name: name, type: type, isPositional: false, isRequired: false,
                          input: constant ? .constant : .value)
        }
        return [
            "a11y": [labelled("label", .text), labelled("hint", .text), labelled("value", .text),
                     labelled("hidden", .bool), labelled("isHeader", .bool), labelled("combine", .bool),
                     labelled("sortPriority", .integer, constant: true)],
            "disabled": [positional("value", .bool)],
            "fallback": [CallParameter(name: "view", type: nil, isPositional: true, isRequired: true, input: .value,
                                       drawnAt: .fallback)],
            "frame": [labelled("width", .builtInEnumeration(.sizing), constant: true),
                      labelled("height", .builtInEnumeration(.sizing), constant: true),
                      labelled("alignment", .builtInEnumeration(.frameAlignment), constant: true)],
            "id": [positional("value", .string, constant: true)],
            "legibilityScrim": [positional("edge", .builtInEnumeration(.scrimEdge), constant: true)],
            "padding": [positional("spacing", .builtInEnumeration(.spacing), constant: true),
                        labelled("edges", .list(.builtInEnumeration(.paddingEdge)), constant: true)],
            "privacySensitive": [positional("value", .bool, constant: true)],
            "skeleton": [positional("value", .bool)],
            "surface": [positional("role", .builtInEnumeration(.surfaceRole))]
        ]
    }()

    /// Checks the views of a block, a region or an arm in `scope`.
    mutating func viewBlock(_ block: SyntaxNode?, in scope: LocalScope) {
        for statement in block?.nodes ?? [] {
            view(statement, in: scope)
        }
    }

    /// Checks the views of a `toolbar` region (8.8.2): each a `ToolbarItem`, whose block holds one view (8.5.1,
    /// 8.10.2). Any other statement is N1107, at its callee or its first token.
    mutating func toolbarBlock(_ block: SyntaxNode?, in scope: LocalScope) {
        for statement in block?.nodes ?? [] {
            let callee = statement.node(.callee)?.ownTokens.filter { $0.kind == .name }
            guard statement.kind == .viewCall, let callee, callee.count == 1, let name = callee.first,
                  text(name) == BuiltInRecord.toolbarItem.rawValue else {
                let place = statement.node(.callee)?.span ?? statement.tokens.first.map(span) ?? statement.span
                report(.wrongCallee, at: place, rule: "8.8.2", "Each view of `toolbar` is a "
                       + "`ToolbarItem(placement: …) { … }`, which holds the view.")
                continue
            }
            let fields = (PropertyTables.records[.toolbarItem] ?? []).map {
                CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: true,
                              input: $0.isConstant ? .constant : .value)
            }
            let arguments = statement.node(.arguments)
            checkArguments(arguments, of: fields, forAtomOrComponent: false,
                           closing: arguments?.ownTokens.last.map(span) ?? span(name), in: scope)
            for item in statement.node(.callBlock)?.nodes ?? [] { view(item, in: scope) }
            oneView(in: statement.node(.callBlock))
        }
    }

    /// Checks one view statement.
    mutating func view(_ node: SyntaxNode, in scope: LocalScope) {
        switch node.kind {
        case .viewCall:
            viewCall(node, in: scope)
        case .ifStatement:
            ifView(node, in: scope)
        case .forStatement:
            forView(node, in: scope)
        case .matchStatement:
            matchView(node, in: scope)
        case .slotPlacement:
            if !actionPlacements.contains(node, in: tree) { reportLater("a slot placement", at: node.span) }
        default:
            for child in node.nodes { _ = value(child, in: scope) }
        }
    }

    /// An `if` in a view and its `else if` branches, walked with a loop since no bracket bounds how many follow:
    /// each block sees what its condition proves (8.5.8). A sensitive condition decides its block and its `else`,
    /// the branches after it included (8.6).
    private mutating func ifView(_ node: SyntaxNode, in scope: LocalScope) {
        var branch: SyntaxNode? = node
        var scope = scope
        while let current = branch, let condition = current.nodes.first {
            scope = deciding(scope, by: place(condition, as: .bool, in: scope), at: condition)
            let blocks = current.nodes.filter { $0.kind == .block }
            viewBlock(blocks.first, in: scope.proving(tests(condition)))
            if blocks.count > 1 { viewBlock(blocks[1], in: scope) }
            branch = current.nodes.dropFirst().first { $0.kind == .ifStatement }
        }
    }

    /// A view statement's call of an atom or a component (8.9.1), and its modifiers (8.9.3). The value of a
    /// `disabled` modifier decides the call it modifies, with its block, when it is sensitive (8.6).
    mutating func viewCall(_ node: SyntaxNode, in scope: LocalScope) {
        guard let calleeNode = node.node(.callee) else { return }
        let names = calleeNode.ownTokens.filter { $0.kind == .name }
        guard let last = names.last else { return }
        guard names.count == 1 else {
            reportLater("a qualified component name", at: calleeNode.span)
            return
        }
        let modifierNodes = node.nodes.filter { $0.kind == .modifier }
        let disabled = modifiers(modifierNodes, in: scope)
        _ = drawnCall(node, callee: calleeNode, name: last, at: .view,
                      in: deciding(scope, by: disabled?.typed, at: disabled?.node ?? calleeNode))
    }

    /// The argument of a parameter whose argument draws a view at `place`: the `fallback` modifier's one view call
    /// (8.9.3). A call of one name is checked as a view statement's call is (8.9.1), and one of a qualified TypeName
    /// is chapter 10's, as in a view. Any other argument is an expression, whose own rules give its first error
    /// (8.5.6), and a value is N0401.
    mutating func drawnArgument(_ node: SyntaxNode, at place: TypeNamePlace, in scope: LocalScope) {
        if node.kind == .callExpression, let callee = node.nodes.first, let names = Self.names(of: callee),
           let last = names.last, names.count == 1 || text(last).first?.isUppercase == true {
            if names.count == 1 {
                _ = drawnCall(node, callee: callee, name: last, at: place, in: scope)
            } else {
                reportLater("a qualified component name", at: callee.span)
            }
            return
        }
        guard value(node, in: scope) != nil else { return }
        _ = mismatch(node, "a call of an atom or a component, such as `ProgressView()`", rule: "8.9.3")
    }

    /// The call `node` of an atom or a component where a view is drawn, at `place` (8.9.1), its callee the node
    /// `callee` holding the one name `name`. An atom's call matches its parameters (8.9.2), fills its block and gets
    /// a name for VoiceOver (8.10.1); a component's matches its parameters and draws what decides it (8.6), and a
    /// block on it is chapter 10's. False when the callee names neither, which is reported.
    private mutating func drawnCall(
        _ node: SyntaxNode, callee: SyntaxNode, name: Token, at place: TypeNamePlace, in scope: LocalScope
    ) -> Bool {
        let arguments = node.node(.arguments)
        let closing = arguments?.ownTokens.last.map(span) ?? span(name)
        switch typeNameCall(name, callee: callee, at: place, in: scope) {
        case .atom(let atomName)?:
            guard let atom = context.vocabulary.atoms.first(where: { $0.name == atomName }) else { return false }
            checkArguments(arguments, of: Self.parameters(of: atom), forAtomOrComponent: true, closing: closing,
                           in: scope)
            callBlock(node.node(.callBlock), of: atom, in: scope)
            accessibleName(of: node, atom, at: callee.span)
        case .component(let component)?:
            checkArguments(arguments, of: parameters(of: context.signatures.parameters[component] ?? []),
                           forAtomOrComponent: true, closing: closing, in: scope)
            decideComponent(component, at: callee.span, in: scope)
            if let block = node.node(.callBlock), let open = block.tokens.first {
                reportLater("a block on a call of a component", at: span(open))
            }
        default:
            return false
        }
        return true
    }

    /// The parameters of an atom (8.9.2): its one unlabelled property first, then the others.
    static func parameters(of atom: Vocabulary.Atom) -> [CallParameter] {
        let unlabelled = atom.unlabelled.map {
            [CallParameter(name: $0.name, type: $0.type, isPositional: true, isRequired: $0.isRequired,
                           input: $0.input)]
        } ?? []
        return unlabelled + atom.labelled.map {
            CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: $0.isRequired, input: $0.input)
        }
    }

    /// The block of an atom's call (8.10.1): its slot fills and `on` handlers, and its view statements, which are
    /// its children when the atom takes children, and otherwise fill its `content` slot with one view. An atom with
    /// neither is N0412 at the first statement.
    private mutating func callBlock(_ block: SyntaxNode?, of atom: Vocabulary.Atom, in scope: LocalScope) {
        var events: Set<String> = []
        var content: [SyntaxNode] = []
        for item in block?.nodes ?? [] {
            switch item.kind {
            case .slotFill:
                slotFill(item, of: atom, in: scope)
            case .onHandler:
                handler(item, events: atom.events, of: "`\(atom.name)`", seen: &events, in: scope)
            default:
                view(item, in: scope)
                if !actionPlacements.contains(item, in: tree) { content.append(item) }
            }
        }
        guard let first = content.first, !atom.takesChildren, let open = block?.tokens.first else { return }
        guard atom.slots.contains("content") else {
            report(.childrenNotAllowed, at: first.spanWithoutLineEnd(in: tree), rule: "8.10.1", "`\(atom.name)` "
                   + "takes neither children nor content, so its block holds no view.")
            return
        }
        oneView(content, opening: span(open))
    }

    /// A slot fill `slot name { … }` of an atom's call (8.10.1): a slot the atom has (N0410), holding one view. One
    /// with payload names is D26.
    private mutating func slotFill(_ item: SyntaxNode, of atom: Vocabulary.Atom, in scope: LocalScope) {
        guard let name = item.ownTokens.first(where: { $0.kind == .name && text($0) != "slot" }) else { return }
        guard atom.slots.contains(text(name)) else {
            reportUnknown(.unknownSlot, text(name), at: span(name), among: atom.slots,
                          "among the slots of `\(atom.name)`")
            return
        }
        if let payload = item.node(.payloadNames), let open = payload.tokens.first {
            reportLater("a slot fill with payload names", at: span(open))
            return
        }
        viewBlock(item.node(.block), in: scope)
        oneView(in: item.node(.block))
    }

    /// The rule of a name for VoiceOver (8.10.1): a call of an atom that needs one gets it from the property the
    /// vocabulary names, from the `label` of its `a11y` modifier, or from `hidden: true` there. A value that is
    /// `""` or `verbatim("")` gives none. A call that gets none is N0608 at its callee, an error of step 3.
    private mutating func accessibleName(of call: SyntaxNode, _ atom: Vocabulary.Atom, at callee: SourceSpan) {
        guard case .needed(let property) = atom.accessibleName else { return }
        func argument(_ label: String, of arguments: SyntaxNode?, positional: Bool = false) -> SyntaxNode? {
            arguments?.nodes.first { argument in
                argument.kind == .argument && (argument.ownTokens.first.map(text) == label
                    || (positional && argument.ownTokens.isEmpty))
            }?.nodes.first
        }
        if let property, let value = argument(property, of: call.node(.arguments),
                                                positional: atom.unlabelled?.name == property),
           !isEmptyText(value) { return }
        for modifier in call.nodes where modifier.kind == .modifier
            && modifier.ownTokens.first(where: { $0.kind == .name }).map(text) == "a11y" {
            let arguments = modifier.node(.arguments)
            if let label = argument("label", of: arguments), !isEmptyText(label) { return }
            if let hidden = argument("hidden", of: arguments), hidden.text == "true" { return }
        }
        report(.missingAccessibleName, at: callee, rule: "8.10.1", "`\(atom.name)` needs a name for VoiceOver: "
               + (property.map { "give `\($0)`, or " } ?? "") + "add `.a11y(label: …)`, or `.a11y(hidden: true)`.")
    }

    /// Whether `node` is the empty string literal, alone or as `verbatim("")`, which gives no name.
    private func isEmptyText(_ node: SyntaxNode) -> Bool {
        if plainString(node) == "" { return true }
        guard node.kind == .callExpression, node.nodes.first?.text == "verbatim",
              let argument = node.node(.arguments)?.nodes.first(where: { $0.kind == .argument })?.nodes.first
        else { return false }
        return plainString(argument) == ""
    }

    /// An `on` handler of one of `events`: an action block (8.10), run from its event. A second handler of an event
    /// that `seen` holds is N1104 at its event's name (8.8.2).
    mutating func handler(
        _ node: SyntaxNode, events: [Vocabulary.Event], of owner: String, seen: inout Set<String>, in scope: LocalScope
    ) {
        guard let name = node.ownTokens.first(where: { $0.kind == .name && text($0) != "on" }) else { return }
        guard let event = events.first(where: { $0.name == text(name) }) else {
            reportUnknown(.unknownEvent, text(name), at: span(name), among: events.map(\.name),
                          "among the events of \(owner)")
            return
        }
        if !seen.insert(text(name)).inserted {
            report(.givenTwice, at: span(name), rule: "8.8.2", found: text(name),
                   "\(owner.prefix(1).uppercased() + owner.dropFirst()) has a handler of `\(text(name))` already. "
                   + "Join the two.")
        }
        if let payload = node.node(.payloadNames), let open = payload.tokens.first {
            reportLater("an `on` handler with payload names", at: span(open))
            return
        }
        actionBlock(node.node(.block), runFrom: .event(isPersonsAction: event.isPersonsAction), in: scope)
    }

    /// The modifiers whose arguments are each optional, of which a call gives at least one (8.9.3).
    private static let atLeastOneArgument: Set<String> = ["a11y", "frame"]

    /// The modifiers of a call (8.9.3). They are keyed: a second one of a name is N1104, at its name.
    /// Gives the value of the `disabled` modifier, with its node, when the call has one and its value is taken.
    private mutating func modifiers(
        _ nodes: [SyntaxNode], in scope: LocalScope
    ) -> (typed: Typed, node: SyntaxNode)? {
        var seen: Set<String> = []
        var disabled: (typed: Typed, node: SyntaxNode)?
        for node in nodes {
            guard let name = node.ownTokens.first(where: { $0.kind == .name }) else { continue }
            if !seen.insert(text(name)).inserted {
                report(.givenTwice, at: span(name), rule: "8.9.3", found: text(name), "The call has `.\(text(name))` "
                       + "already: a modifier names one key of its node, so a call gives it once.")
            }
            let given = modifier(node, in: scope)
            if text(name) == "disabled", disabled == nil, let value = given["value"] {
                disabled = (value, node)
            }
        }
        return disabled
    }

    /// A modifier (8.9.3): its name, and its arguments matched to its parameters. One whose row asks for at least
    /// one argument and that has none is N0403 at its `)`. Gives the values its parameters take, by name.
    private mutating func modifier(_ node: SyntaxNode, in scope: LocalScope) -> [String: Typed] {
        guard let name = node.ownTokens.first(where: { $0.kind == .name }) else { return [:] }
        let modifier = text(name)
        if modifier == "componentTokens" {
            reportLater("`componentTokens`", at: span(name))
            return [:]
        }
        guard let parameters = Self.modifierParameters[modifier] else {
            reportUnknown(.unknownModifier, modifier, at: span(name), rule: "8.9.3", among: PropertyTables.modifiers,
                          "among the modifiers")
            return [:]
        }
        let arguments = node.node(.arguments)
        let given = checkArguments(arguments, of: parameters, forAtomOrComponent: false,
                                   closing: arguments?.ownTokens.last.map(span) ?? span(name), in: scope)
        let values = arguments?.nodes.filter { $0.kind == .argument } ?? []
        if Self.atLeastOneArgument.contains(modifier), values.isEmpty, let close = arguments?.ownTokens.last {
            report(.missingProperty, at: span(close), rule: "8.9.3", "`.\(modifier)` takes at least one argument.")
        }
        modifierBounds(modifier, values)
        return given
    }

    /// The bounds of a modifier's values (8.9.3), rules of the IR that step 5 finds (8.12), at the argument's value:
    /// a `sortPriority` from -100 to 100, N0110; `edges` of 1 to 6 cases, N0110, none of them twice, N0109; and an
    /// `id` that is an identifier (0.1 §2), N0109.
    private mutating func modifierBounds(_ modifier: String, _ arguments: [SyntaxNode]) {
        for argument in arguments {
            guard let value = argument.nodes.first else { continue }
            switch (modifier, argument.ownTokens.first.map(text)) {
            case ("a11y", "sortPriority"?):
                guard let number = Bounds.number(value, in: tree), number < -100 || number > 100 else { continue }
                report(.outOfRange, at: value.span, rule: "8.9.3", step: .intermediateRepresentation,
                       "A `sortPriority` is from -100 to 100.")
            case ("padding", "edges"?):
                edges(value)
            case ("id", nil):
                guard let written = plainString(value), !Forms.isIdentifier(written) else { continue }
                report(.invalidFormat, at: value.span, rule: "8.9.3", found: written, step: .intermediateRepresentation,
                       "An `id` is an identifier: lower camel case ASCII letters and digits, 1 to 48 characters.")
            default:
                continue
            }
        }
    }

    /// The `edges` of `padding`: a list literal of 1 to 6 cases, N0110, none of them twice, N0109; a list that breaks
    /// both is N0110 (8.12).
    private mutating func edges(_ list: SyntaxNode) {
        guard list.kind == .listLiteral else { return }
        let edges = list.nodes.map(\.text)
        if edges.isEmpty || edges.count > 6 {
            report(.outOfRange, at: list.span, rule: "8.9.3", step: .intermediateRepresentation,
                   "`edges` holds 1 to 6 cases.")
        } else if Set(edges).count < edges.count {
            report(.invalidFormat, at: list.span, rule: "8.9.3", step: .intermediateRepresentation,
                   "`edges` holds each case once.")
        }
    }

    /// The key `node` of a `for` (8.10.4): an `id`, a `string` or an `integer`, else N0401 at it.
    private mutating func forKey(_ node: SyntaxNode, in scope: LocalScope) {
        guard let typed = value(node, in: scope), let type = present(typed, at: node, in: scope) else { return }
        if ![StaticType.id, .string, .integer].contains(type) {
            _ = mismatch(node, "an `id`, a `string` or an `integer`, which keys a row", rule: "8.10.4")
        }
    }

    /// `for e, i in xs key k { … }` in a view (8.10.4): `xs` a list, `e` its element and `i` its position, and `k` an
    /// `id`, a `string` or an `integer`, read with them bound. The IR names the element `e` and the position `index`
    /// (9.2), so an element named as a 0.1 root is D28; the position may have any name.
    private mutating func forView(_ node: SyntaxNode, in scope: LocalScope) {
        let words: Set<String> = ["for", "in", "key"]
        let own = node.ownTokens.filter { $0.kind == .name && !words.contains(text($0)) }
        let expressions = node.nodes.filter { $0.kind != .block }
        guard let element = own.first, let list = expressions.first else { return }
        guard !Self.laterElementNames.contains(text(element)) else {
            reportLater("a `for` element named as one of the runtime's roots", at: span(element))
            return
        }
        if list.kind == .listLiteral, let bracket = list.tokens.first {
            reportLater("a list literal as the list of a `for`", at: span(bracket))
            readNames(in: node, in: scope)
            return
        }
        var elementType: StaticType?
        var sensitivity = Sensitivity.plain
        if let typed = value(list, in: scope), let type = present(typed, at: list, in: scope) {
            guard case .list(let inner) = type else {
                _ = mismatch(list, "a list", rule: "8.10.4")
                return
            }
            elementType = inner
            sensitivity = typed.sensitivity
        }
        var symbols = [Symbol(text(element), .forElement(text(element)), type: elementType, at: span(element),
                              path: text(element), sensitivity: sensitivity)]
        if own.count > 1 {
            symbols.append(Symbol(text(own[1]), .forPosition, type: .integer, at: span(own[1]),
                                  mustBeRead: true, sensitivity: sensitivity))
        }
        var inner = introducing(symbols, into: scope)
        inner.fors.append(own.count > 1 ? span(own[1]).start : nil)
        if expressions.count > 1 { forKey(expressions[1], in: inner) }
        viewBlock(node.node(.block), in: inner)
        oneView(in: node.node(.block))
        reportUnread(symbols, readIn: node.nodes)
    }
}
