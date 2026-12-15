import NamusSyntax

/// What a sensitive decision decides through the components it draws (spec 8.6): the handlers and bindings of each
/// component's views, at any depth, with those of the components it draws in turn. A component and the calls that
/// draw it may be in any files, so this is gathered file by file and settled once every file is checked.
struct ComponentDecisions: Sendable {
    /// A call of a component in the block or arm of sensitive decisions.
    struct Call: Sendable {
        /// The component's name.
        let component: String
        /// The file the call is in.
        let file: String
        /// The call's callee, where its N0505 is.
        let span: SourceSpan
        /// The decisions whose block or arm holds it, of the declaration that holds it.
        let decisions: [Decision]
    }

    /// What each component's views hold that the table refuses under some decisions, by the component's name.
    private var decided: [String: [Decided]] = [:]
    /// The components each component's views draw.
    private var draws: [String: Set<String>] = [:]
    /// The calls that sensitive decisions draw.
    private var calls: [Call] = []

    /// Adds the component `name`, whose views hold `decided` and draw `draws`.
    mutating func addComponent(_ name: String, decided: [Decided], draws: Set<String>) {
        self.decided[name] = decided
        self.draws[name] = draws
    }

    /// Adds a call that sensitive decisions draw.
    mutating func addCall(_ call: Call) {
        calls.append(call)
    }

    /// Adds what `other` gathered.
    mutating func formUnion(_ other: ComponentDecisions) {
        decided.merge(other.decided) { $1 }
        draws.merge(other.draws) { $1 }
        calls += other.calls
    }

    /// N0505 at each call, an error of step 3, for each statement or binding of the component's views, at any depth,
    /// that the table refuses under one of the call's decisions: one for each, with its decisions and its own place
    /// as the related locations.
    func report(into findings: inout Findings) {
        for call in calls {
            for decided in decidedThrough(call.component) {
                let refusing = call.decisions.filter { !decided.isAllowed(under: $0) }
                guard !refusing.isEmpty else { continue }
                findings.report(Diagnostic(
                    .sensitiveFlow, file: call.file, at: .span(call.span), rule: "8.6",
                    related: refusing.map(\.related) + [decided.related],
                    message: "A sensitive decision draws `\(call.component)`, and in it \(decided.learner) would "
                        + "learn what decided it. Move the call out of the decision, or let that place take "
                        + "sensitive values."))
            }
        }
    }

    /// What the views of `component` hold, with what the views of the components it draws hold, at any depth; each
    /// component once, so a cycle of components ends.
    private func decidedThrough(_ component: String) -> [Decided] {
        var visited: Set<String> = []
        var pending = [component]
        var found: [Decided] = []
        while let next = pending.popLast() {
            guard visited.insert(next).inserted else { continue }
            found += decided[next] ?? []
            pending += (draws[next] ?? []).sorted()
        }
        return found
    }
}
