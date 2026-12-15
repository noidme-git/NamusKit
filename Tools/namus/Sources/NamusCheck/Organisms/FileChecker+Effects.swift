import NamusSyntax

// Effects (spec 8.11.2): what a call statement runs, `await` written exactly on an effect that finishes later, and
// each effect's arguments and result.

extension FileChecker {
    /// A call statement (8.11.2): an action, or an effect that finishes at once. One that finishes later without
    /// `await` is N1206 at the callee. Whether the statements after it lower into its `then`.
    mutating func callStatement(_ call: SyntaxNode, at place: ActionPlace, in scope: LocalScope) -> Bool {
        guard call.kind == .callExpression, let calleeNode = call.nodes.first,
              let run = statementCallee(calleeNode, in: scope) else { return false }
        let later = finishesLater(run)
        if later { reportAwaitMismatch(at: calleeNode, finishesLater: true, written: .none) }
        runArguments(run, call.node(.arguments), at: calleeNode, in: scope)
        return later && place.allowsLaterEffect
    }

    /// What checking an effect call found.
    struct CheckedEffect {
        /// The effect's result, if it has one.
        var result: StaticType?
        /// What makes its result sensitive (8.6; 0.1 §4): the request's sensitive values, an endpoint's result marked
        /// `sensitive`, or a capability's result, which is sensitive unless its registration says otherwise.
        var resultSensitivity = Sensitivity.plain
        /// Whether the statements after it lower into its `then`.
        var opensThen: Bool
    }

    /// An effect call written with `try` or `await` (8.11.2, 8.11.3). `try?` is D32 at the `try`. `await` marks an
    /// effect that finishes later, and `try await` is read as `await`; `await` on one that finishes at once, no
    /// `await` on one that finishes later, and `try` without `await` are N1206 at the callee. An effect that
    /// finishes later where the place takes none is outside the shapes of 8.11.3: D32 at its first word. Nil when
    /// the effect is a construct of chapter 10, or its callee runs nothing.
    mutating func effectStatement(
        _ node: SyntaxNode, at place: ActionPlace, in scope: LocalScope
    ) -> CheckedEffect? {
        guard let word = node.ownTokens.first else { return nil }
        if Self.isOptionalTry(node) {
            reportLater("`try?`", at: span(word))
            readNames(in: node, in: scope)
            return nil
        }
        guard let call = node.node(.callExpression), let calleeNode = call.nodes.first,
              let run = statementCallee(calleeNode, in: scope) else { return nil }
        let later = finishesLater(run)
        let written = effectWords(of: node)
        if !written.awaits || !later {
            reportAwaitMismatch(at: calleeNode, finishesLater: later, written: written)
        } else if !place.allowsLaterEffect {
            reportLater("an effect that finishes later outside the shapes of 8.11.3", at: span(word))
            readNames(in: node, in: scope)
            return nil
        }
        let enclosing = reading
        reading = .plain
        let result = runArguments(run, call.node(.arguments), at: calleeNode, in: scope)
        var sensitivity = reading
        reading = enclosing.joined(reading)
        switch run {
        case .endpoint(let library, let name):
            if context.signatures.endpoints[library]?[name]?.isResultSensitive == true { sensitivity.join(.marked) }
        case .effect(let name):
            if context.vocabulary.capabilities.contains(where: { $0.name == name && $0.result != nil }) {
                sensitivity.join(.carried)
            }
        case .action:
            break
        }
        return CheckedEffect(result: result, resultSensitivity: sensitivity,
                             opensThen: later && place.allowsLaterEffect)
    }

    /// The words an effect call is written with, before its callee (5.7).
    struct EffectWords {
        /// Whether `try` is written.
        let tries: Bool
        /// Whether `await` is written.
        let awaits: Bool

        /// Neither word, as in a call statement.
        static let none = EffectWords(tries: false, awaits: false)
    }

    /// The words the effect call `node` is written with.
    func effectWords(of node: SyntaxNode) -> EffectWords {
        let words = node.ownTokens.map(text)
        return EffectWords(tries: words.contains(Keyword.try.rawValue), awaits: words.contains(Keyword.await.rawValue))
    }

    /// N1206 at `callee` (8.11.2): an effect that finishes later is written `await`, and only such an effect; `try`
    /// without `await` marks nothing. `written` says which words the call has.
    mutating func reportAwaitMismatch(at callee: SyntaxNode, finishesLater: Bool, written: EffectWords) {
        let alone = written.tries && !written.awaits ? "`try` alone marks nothing. " : ""
        let words = [written.tries ? "`try`" : nil, written.awaits ? "`await`" : nil].compactMap(\.self)
        report(.awaitMismatch, at: callee.span, rule: "8.11.2", alone + (finishesLater
               ? "This effect finishes later: write `await` before it."
               : "This finishes at once: write it without \(words.joined(separator: " and "))."))
    }

    /// What the callee of an action statement runs (8.11.2), with a name nothing declares reported as 8.4.3 says.
    /// An endpoint without a `backend`, a function, a value and a TypeName are N1107 at the callee.
    mutating func statementCallee(_ calleeNode: SyntaxNode, in scope: LocalScope) -> CallRun? {
        switch callee(calleeNode, at: .statement, in: scope) {
        case .action(let name)?:
            return .action(name)
        case .effect(let name)?:
            return .effect(name)
        case .endpoint(let library, let name)?:
            guard context.signatures.endpoints[library]?[name]?.hasBackend == true else {
                report(.wrongCallee, at: calleeNode.span, rule: "8.5.6", "An endpoint without a `backend` isn't an "
                       + "effect.")
                return nil
            }
            return .endpoint(library: library, name: name)
        case .function?, .value?, .typeName?:
            report(.wrongCallee, at: calleeNode.span, rule: "8.4.1", "This isn't an action or an effect: a function "
                   + "as a statement does nothing, and a value can't be run.")
            return nil
        case nil:
            return nil
        }
    }

    /// The arguments of a call of `run` (8.11.2), checked, and its result. An action call with arguments is D29.
    @discardableResult
    mutating func runArguments(
        _ run: CallRun, _ arguments: SyntaxNode?, at callee: SyntaxNode, in scope: LocalScope
    ) -> StaticType? {
        useCapability(run, at: callee, in: scope)
        decideRun(run, arguments, at: callee, in: scope)
        switch run {
        case .action:
            if let first = arguments?.nodes.first(where: { $0.kind == .argument }) {
                reportLater("an action call with arguments", at: first.span)
            }
            return nil
        case .effect(let name):
            return effectArguments(name, arguments, at: callee, in: scope)
        case .endpoint(let library, let name):
            guard let endpoint = context.signatures.endpoints[library]?[name] else { return nil }
            checkArguments(arguments, of: parameters(of: endpoint), forAtomOrComponent: false,
                           closing: arguments?.ownTokens.last.map(span) ?? callee.span, in: scope)
            return endpoint.result
        }
    }

    /// The arguments of the built-in effect or capability `name` (8.11.2), and its result.
    mutating func effectArguments(
        _ name: String, _ arguments: SyntaxNode?, at callee: SyntaxNode, in scope: LocalScope
    ) -> StaticType? {
        let values = arguments?.nodes.filter { $0.kind == .argument } ?? []
        guard let effect = BuiltInEffect(rawValue: name) else {
            let capability = context.vocabulary.capabilities.first { $0.name == name }
            let parameters = capability?.parameters.map {
                CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: $0.isRequired,
                              input: $0.input, sink: Self.sink(of: $0))
            } ?? []
            checkArguments(arguments, of: parameters, forAtomOrComponent: false,
                           closing: arguments?.ownTokens.last.map(span) ?? callee.span, in: scope)
            return capability?.result
        }
        builtInArguments(effect.arguments, values.compactMap(\.nodes.first), in: scope)
        return effect.result
    }

    /// The argument values `values` of a built-in effect that takes `arguments` (8.11.2).
    private mutating func builtInArguments(
        _ arguments: BuiltInEffect.Arguments, _ values: [SyntaxNode], in scope: LocalScope
    ) {
        guard let first = values.first else { return }
        switch arguments {
        case .screenCall: navigation(first, values.dropFirst(), in: scope)
        case .tab: place(first, as: .entries(.tab), in: scope)
        case .link:
            place(first, as: .entries(.link), in: scope)
            linkArguments(values.dropFirst(), in: scope)
        case .state, .alert, .source: memberArgument(first, arguments, in: scope)
        case .share:
            for value in values { _ = self.value(value, in: scope) }
        case .themeID: stringName(first, .themeChoice)
        case .permission: permission(first, in: scope)
        case .none: break
        }
    }

    /// The arguments of `navigate.push` and `navigate.present` (8.11.2): a screen call, then `present`'s `style`.
    private mutating func navigation(_ call: SyntaxNode, _ styles: ArraySlice<SyntaxNode>, in scope: LocalScope) {
        screenCall(call, in: scope)
        for style in styles { place(style, as: .builtInEnumeration(.presentStyle), in: scope) }
    }

    /// The permission `permission.request` asks for (8.11.2): a case of `Permission`, N0401 when it is another
    /// value, and a constant, since IR 0.1 names the permission and takes no formula there: N0415 at a case a
    /// condition chooses.
    private mutating func permission(_ node: SyntaxNode, in scope: LocalScope) {
        let expected = StaticType.builtInEnumeration(.permission)
        guard let typed = value(node, expecting: expected, in: scope) else { return }
        guard typed.type == expected else {
            _ = mismatch(node, "a case of `Permission`, such as `.camera`", rule: "8.11.2")
            return
        }
        guard typed.isConstant else {
            report(.constantRequired, at: node.span, rule: "8.11.2", "A permission is a constant: write one case, "
                   + "such as `.camera`, and choose between two requests in the action.")
            return
        }
    }

    /// The values a `link.open` gives its link's parameters: a link leaves the device, so none is sensitive (0.1 §15).
    private mutating func linkArguments(_ values: ArraySlice<SyntaxNode>, in scope: LocalScope) {
        for value in values {
            if let typed = self.value(value, in: scope) { flow(typed, at: value, into: .refused("a link")) }
        }
    }

    /// The argument of `state.reset`, `alert.show`, `data.reload` or `data.loadMore`: a member of the declaration.
    private mutating func memberArgument(
        _ node: SyntaxNode, _ kind: BuiltInEffect.Arguments, in scope: LocalScope
    ) {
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
        if let member = members.first(where: { $0.name == name }) {
            _ = lookup(name, in: scope)
            model.resolutions[CheckedModel.NodeID(node, in: tree)] = member.resolution
            return
        }
        let code: DiagnosticCode = kind == .alert ? .unknownAlert : kind == .source ? .unknownSource : .unknownState
        let what = kind == .alert ? "among the screen's alerts" : kind == .source ? "among the screen's sources"
            : "among the states here"
        reportUnknown(code, name, at: span(token), among: members.map(\.name), what)
    }

    /// A parameter of a declaration, matched by its label.
    static func labelled(_ symbol: Symbol) -> CallParameter {
        CallParameter(name: symbol.name, type: symbol.type, isPositional: false, isRequired: true, input: .value)
    }

    /// The parameters of the screen or the component `declaration`, each matched by its label and taking a
    /// sensitive value only when it is marked `sensitive` (8.6).
    func parameters(of declaration: String) -> [CallParameter] {
        (context.signatures.parameters[declaration] ?? []).map { symbol in
            var parameter = Self.labelled(symbol)
            parameter.sink = sink(of: symbol)
            parameter.declaration = declaration
            return parameter
        }
    }

    /// The parameters of `endpoint`, each matched by its label and taking a sensitive value only when it is marked
    /// `sensitive` and the endpoint's backend allows one (8.6).
    func parameters(of endpoint: EndpointSignature) -> [CallParameter] {
        endpoint.parameters.map { symbol in
            var parameter = Self.labelled(symbol)
            parameter.sink = sink(of: symbol, of: endpoint)
            return parameter
        }
    }
}
