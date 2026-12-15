import NamusSyntax

// Sensitive values (spec 8.6, 8.12; 0.1 §4, §15): where a sensitive value may flow, and what a sensitive decision
// decides. A value is as sensitive as what it reads (``FileChecker/reading``); a decision is the condition of an `if`
// or the value a `match` matches, when it is sensitive, and the table of 8.6 says what it may decide.

/// Where a value goes, as the marks of 8.6 and the table of 0.1 §15 see it.
enum FlowSink: Hashable, Sendable {
    /// A place a sensitive value may go: the screen, in an atom's properties; sensitive state; a parameter marked
    /// `sensitive`; the share sheet.
    case open
    /// A parameter marked `plain` of a screen, a component or an endpoint, named for the message. Only the compiler
    /// reads the mark (8.6).
    case plainParameter(String)
    /// A place the 0.1 table refuses a sensitive value, named for the message: plain state, a link, an endpoint
    /// whose backend takes none, or a capability's or a native screen's parameter not marked sensitive.
    case refused(String)
    /// An argument of a source's call whose endpoint, named for the message, marks its result `plain`: what answers
    /// a request that sent a sensitive value is sensitive, and the mark says so (8.8.6).
    case plainResult(String)
}

extension FileChecker {
    // MARK: - Flows

    /// The rule of where a sensitive value flows (8.6; 0.1 §15): `typed`, the value of `node`, goes to `sink`. A
    /// sensitive value where the sink takes none is N0505 at the expression. The rules of the IR find it (8.12) when
    /// the IR sees both the value's sensitivity and the sink; when only the compiler does, through a mark on a
    /// parameter, the result of an endpoint an action calls or the status values of a source, it is an error of
    /// step 3.
    mutating func flow(_ typed: Typed, at node: SyntaxNode, into sink: FlowSink) {
        let sensitivity = typed.sensitivity
        guard sensitivity.isSensitive else { return }
        switch sink {
        case .open:
            return
        case .plainParameter(let parameter):
            report(.sensitiveFlow, at: node.span, rule: "8.6", "This value is sensitive, and \(parameter) is marked "
                   + "`plain`. Mark the parameter `sensitive`, or give it a plain value.")
        case .refused(let place):
            let isCarried = !sensitivity.isMarked && sensitivity.statuses.isEmpty
            report(.sensitiveFlow, at: node.span, rule: isCarried ? "0.1 §15" : "8.6",
                   step: isCarried ? .intermediateRepresentation : .source,
                   "This value is sensitive, and \(place) takes no sensitive value. Give it a plain value.")
        case .plainResult(let endpoint):
            report(.sensitiveFlow, at: node.span, rule: "8.8.6", "This value is sensitive, so what \(endpoint) "
                   + "answers is sensitive too. Mark its result `sensitive`.")
        }
    }

    /// Where the value of a parameter of a screen, a component or an endpoint goes: anywhere when the parameter is
    /// marked `sensitive`, which an endpoint's backend must allow too; otherwise only a plain value.
    func sink(of parameter: Symbol, of endpoint: EndpointSignature? = nil) -> FlowSink {
        guard parameter.sensitivity.isSensitive else { return .plainParameter("the parameter `\(parameter.name)`") }
        guard let endpoint, endpoint.kind == .backend || endpoint.kind == .socket,
              !context.signatures.takesSensitiveValues(endpoint) else { return .open }
        return .refused("the backend `\(endpoint.backend ?? "")`, without `allowsSensitive`,")
    }

    /// Where the value of a parameter of a capability or a native screen goes: anywhere when its registration marks
    /// it sensitive, and otherwise only a plain value.
    static func sink(of parameter: Vocabulary.Parameter) -> FlowSink {
        parameter.isSensitive ? .open : .refused("the parameter `\(parameter.name)`")
    }

    // MARK: - Decisions

    /// `scope` with the decision that `typed`, the condition or the matched value at `node`, makes when it is
    /// sensitive (8.6): it decides what the block or arm holds.
    func deciding(_ scope: LocalScope, by typed: Typed?, at node: SyntaxNode) -> LocalScope {
        guard let typed, typed.sensitivity.isSensitive else { return scope }
        var scope = scope
        scope.decisions.append(Decision(file: tree.source.path, span: node.span, sensitivity: typed.sensitivity))
        return scope
    }

    /// Records `decided`, which stands where `scope` is, for the decisions that may decide it (8.6).
    mutating func decide(_ decided: Decided?, in scope: LocalScope) {
        guard let decided else { return }
        decisions.add(decided, in: scope.owner, under: scope.decisions)
    }

    /// The write of the state `symbol` at `span`, by an assignment, `state.reset` or a binding: the table of 8.6
    /// allows it under a sensitive decision only when the state is sensitive.
    func write(of symbol: Symbol, at span: SourceSpan) -> Decided? {
        guard !symbol.sensitivity.isSensitive else { return nil }
        return Decided(file: tree.source.path, span: span, allowance: .never,
                       learner: "the plain state `\(symbol.name)`")
    }

    /// Records what running `run` with `arguments` at `callee` is, as the table of 8.6 sees it: a call of an action,
    /// whose statements are decided in turn, or an effect.
    mutating func decideRun(_ run: CallRun, _ arguments: SyntaxNode?, at callee: SyntaxNode, in scope: LocalScope) {
        switch run {
        case .action(let name):
            decisions.addCall(of: .action(name), in: scope.owner, under: scope.decisions)
        case .endpoint(let library, let name):
            guard let endpoint = context.signatures.endpoints[library]?[name],
                  !context.signatures.takesSensitiveValues(endpoint) else { return }
            decide(Decided(file: tree.source.path, span: callee.span, allowance: .never,
                           learner: "the backend `\(endpoint.backend ?? "")`, without `allowsSensitive`,"), in: scope)
        case .effect(let name):
            decideEffect(name, arguments?.nodes.filter { $0.kind == .argument } ?? [], at: callee, in: scope)
        }
    }

    /// Records what running the built-in effect or the capability `name` with `values` at `callee` is: an
    /// `alert.show`, whose buttons' statements are decided in turn, or an effect the table of 8.6 refuses under some
    /// decisions. Every other effect is always allowed.
    private mutating func decideEffect(
        _ name: String, _ values: [SyntaxNode], at callee: SyntaxNode, in scope: LocalScope
    ) {
        let first = values.first?.nodes.first.flatMap { $0.kind == .nameExpression ? $0.text : nil }
        var allowance = Decided.Allowance.never
        let learner: String
        switch name {
        case "alert.show":
            if let alert = first { decisions.addCall(of: .alert(alert), in: scope.owner, under: scope.decisions) }
            return
        case "state.reset":
            decide(first.flatMap { declaration[$0] }.flatMap { write(of: $0, at: callee.span) }, in: scope)
            return
        case "data.reload", "data.loadMore":
            guard let source = first, !sensitiveRequests.contains(source) else { return }
            allowance = .onlyFrom(source)
            learner = "the request of `\(source)`, which goes where a sensitive value may not,"
        case "link.open":
            learner = "a link, which leaves the device,"
        case "navigate.push", "navigate.present":
            guard let screen = values.first?.nodes.first, let plain = plainParameter(ofScreenCall: screen) else {
                return
            }
            learner = plain
        default:
            guard let capability = context.vocabulary.capabilities.first(where: { $0.name == name }),
                  let parameter = capability.parameters.first(where: { parameter in
                      !parameter.isSensitive && values.contains { $0.ownTokens.first.map(text) == parameter.name }
                  }) else { return }
            learner = "`\(name)`, whose parameter `\(parameter.name)` takes no sensitive value,"
        }
        decide(Decided(file: tree.source.path, span: callee.span, allowance: allowance, learner: learner), in: scope)
    }

    /// The screen that the screen call `call` gives an argument to a parameter not marked sensitive, said for the
    /// message, or nil when each argument goes to one marked sensitive.
    private func plainParameter(ofScreenCall call: SyntaxNode) -> String? {
        guard call.kind == .callExpression, let callee = call.nodes.first, callee.kind == .nameExpression else {
            return nil
        }
        let screen = callee.text
        let labels = call.node(.arguments)?.nodes.filter { $0.kind == .argument }
            .compactMap { $0.ownTokens.first.map(text) } ?? []
        let plain: String?
        if let parameters = context.signatures.parameters[screen], context.scope.types[screen]?.kind == .screen {
            plain = parameters.first { labels.contains($0.name) && !$0.sensitivity.isSensitive }?.name
        } else if let native = context.vocabulary.nativeScreen(named: screen) {
            plain = native.parameters.first { labels.contains($0.name) && !$0.isSensitive }?.name
        } else {
            plain = nil
        }
        return plain.map { "the screen `\(screen)`, whose parameter `\($0)` is plain," }
    }

    /// Records a call of the component `name` at `callee` (8.6): one the declaration's views draw, and one that the
    /// decisions where `scope` is decide.
    mutating func decideComponent(_ name: String, at callee: SourceSpan, in scope: LocalScope) {
        decisions.addDraw(of: name)
        guard !scope.decisions.isEmpty else { return }
        components.addCall(ComponentDecisions.Call(component: name, file: tree.source.path, span: callee,
                                                   decisions: scope.decisions))
    }

    /// Settles the decisions of the declaration just checked (8.6): N0505, an error of step 3, at each statement or
    /// binding that its decisions decide and the table refuses, once whatever number of decisions refuse it, with
    /// their places as related locations. A component keeps what its views hold, for the decisions that draw it.
    mutating func settleDecisions(of kind: DeclarationKind) {
        for (decided, refusing) in decisions.refused() {
            findings.report(Diagnostic(
                .sensitiveFlow, file: decided.file, at: .span(decided.span), rule: "8.6",
                related: refusing.map(\.related), message: "A sensitive decision decides this, so "
                    + "\(decided.learner) would learn what decided it. Move this out of the decision, or let that "
                    + "place take sensitive values."))
        }
        if kind == .component, let name = declarationName {
            components.addComponent(name, decided: decisions.decidedInViews, draws: decisions.draws)
        }
    }
}
