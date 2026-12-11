/// One value written in a node that a remote value reaches: where it's written, the formulas in it that read the
/// remote value, and how far the furthest of them is reached.
struct RemoteValue: Sendable {
    /// Where a value is written in a node, as far as the remote gate tells places apart.
    enum Place: CaseIterable, Sendable {
        /// The node's `if`, `disabled`, `concealed` or `skeleton`.
        case guardCondition
        /// The surface role the node is drawn on.
        case surface
        /// Words: a text property the node's component declares, or what VoiceOver reads (an `a11y` label,
        /// hint, value or action name).
        case words
        /// A non-text value property the node's component declares, such as a limit or whether it's visible.
        case componentValue
        /// An argument a `Fragment` node binds to a parameter its fragment declares.
        case fragmentArgument
        /// Anything else: a property nothing declares, or a formula where the declaration takes none.
        case unknown
    }

    /// Where the value is written.
    let place: Place
    /// The formulas in the value that a remote value reaches.
    let formulas: [Formula]
    /// The furthest any of them is reached.
    let reach: RemoteReach
}

/// What the remote values in a node decide about it, from least to most.
enum RemoteVerdict: Int, Comparable, Sendable {
    /// They're only shown: the node isn't gated.
    case shows
    /// One is a value of the node's own component that only bounds its own binding: the node is gated, but
    /// keeps that binding, whose state is followed as bounded by a remote value (`RemoteReach.bounded`).
    case boundsBinding
    /// One may decide whether the node, or what it holds, is there: the node is gated.
    case gates

    static func < (lhs: RemoteVerdict, rhs: RemoteVerdict) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension Linker {
    // MARK: The remote gate

    /// The one place that decides whether a remote value gates a node, fail-closed by construction: every value in
    /// the node that a remote value reaches is collected (see `remoteValues(in:schema:context:)`), and the node is
    /// gated unless every one of them is on the allowlist (see `verdict(on:in:context:)`). A place or a shape the
    /// allowlist doesn't name, including a node kind, property or fragment parameter added later, gates.
    ///
    /// A gated node holds no guarded effect: not in its events, its accessibility actions, its children, its slots,
    /// its fallback or a fragment it inserts, and it binds no state, except for the binding a remote limit only
    /// bounds.
    func remoteGate(of node: Node, schema: ComponentSchema?, in outer: NodeScope) -> NodeScope {
        var scope = outer
        scope.bindsUnderRemoteLimit = false
        guard !scope.isGated else { return scope }
        let context = scope.formulas
        let verdict = remoteValues(in: node, schema: schema, context: context)
            .map { verdict(on: $0, in: node, context: context) }
            .max() ?? .shows
        switch verdict {
        case .shows:
            break
        case .boundsBinding:
            scope.isGated = true
            scope.bindsUnderRemoteLimit = true
        case .gates:
            scope.isGated = true
        }
        return scope
    }

    /// Every value written in `node` that a remote value reaches, with its place: the node's guards, its surface,
    /// what VoiceOver reads, and every one of its properties, declared or not. A `Fragment` node is first expanded:
    /// its properties other than `fragment` are bound to the parameters of the fragment it names, so they're
    /// collected as arguments like any other value. The fragment's body is checked on its own, with a parameter
    /// followed as bounded when any insertion binds a bounded value to it, which is what expanding every insertion
    /// would find, or stricter; a value a remote value chose gates here and is refused as an argument.
    func remoteValues(in node: Node, schema: ComponentSchema?, context: FormulaContext) -> [RemoteValue] {
        let modifiers = node.modifiers
        let accessibility = node.accessibility
        var written: [(RemoteValue.Place, [Formula])] = [(.guardCondition, node.condition.map { [$0] } ?? [])]
        for guardValue in [modifiers.disabled, modifiers.concealed, modifiers.skeleton] {
            written.append((.guardCondition, guardValue?.formulas ?? []))
        }
        written.append((.surface, modifiers.surface?.formulas ?? []))
        for words in [accessibility.label, accessibility.hint, accessibility.value] {
            written.append((.words, words?.formulas ?? []))
        }
        for action in accessibility.actions {
            written.append((.words, action.name.formulas))
        }
        let parameters = fragmentParameters(of: node)
        for (name, value) in node.properties {
            written.append((place(ofProperty: name, schema: schema, parameters: parameters), value.formulas))
        }
        return written.compactMap { place, formulas in
            let remote = formulas.filter(context.readsRemote)
            guard let reach = remote.map(context.remoteReach(of:)).max() else { return nil }
            return RemoteValue(place: place, formulas: remote, reach: reach)
        }
    }

    /// The allowlist: the only remote values that don't gate their node outright. Each entry is a shape that is
    /// never unavailable, so it can't swap the node for its fallback or placeholder, in a place where the value can't
    /// decide what a person can reach. Every entry needs both of these:
    ///
    /// - the node has no fallback, so no value of the node picks between two trees;
    /// - each formula that reads the remote value is a plain read of a value that's always there (see
    ///   `isAlwaysThere(_:in:)`): settings have defaults, bounded state has an initial value, and a value that may be
    ///   missing has an optional type, so such a read never fails at run time.
    ///
    /// Then, by place:
    ///
    /// - **Words** only show, so they don't gate.
    /// - **A component value**, such as a `Stepper`'s `maximum`, gates its node, but a limit only bounds what the
    ///   node's own binding can hold, so that binding stays and its state is followed as bounded.
    /// - **A fragment argument** a remote value only bounds doesn't gate: its parameter is followed as bounded in the
    ///   fragment's body, which is checked as the node's own. One a remote value chose gates, and is also refused
    ///   where it's given (see `checkArgument`).
    ///
    /// Everything else gates: a guard, a surface, a property nothing declares, any shape that can be unavailable and
    /// any place this list doesn't name.
    func verdict(on value: RemoteValue, in node: Node, context: FormulaContext) -> RemoteVerdict {
        guard node.fallback == nil, value.formulas.allSatisfy({ isAlwaysThere($0, in: context) }) else {
            return .gates
        }
        switch value.place {
        case .words: return .shows
        case .componentValue: return .boundsBinding
        case .fragmentArgument: return value.reach == .bounded ? .shows : .gates
        case .guardCondition, .surface, .unknown: return .gates
        }
    }

    /// Whether `formula` always has a value where it's written: only a plain read of a path whose type isn't
    /// optional. An index, arithmetic, a function or a conditional can fail (an index out of range, a division by
    /// zero, two currencies), and so can a value that may be missing, or a formula that doesn't type-check.
    func isAlwaysThere(_ formula: Formula, in context: FormulaContext) -> Bool {
        guard formula.syntax.path != nil,
              let value = try? FormulaTypeChecker(table: table).check(formula, in: context)
        else { return false }
        return !value.type.isOptional
    }

    /// Where a property is written: its component's declaration, or, in a `Fragment` node, the parameter of the
    /// fragment it names.
    private func place(
        ofProperty name: Identifier,
        schema: ComponentSchema?,
        parameters: [Identifier: ValueType]?
    ) -> RemoteValue.Place {
        if let parameters, name != "fragment" {
            return parameters[name] == nil ? .unknown : .fragmentArgument
        }
        guard let property = schema?.property(named: name), property.input == .value else { return .unknown }
        return property.type.unwrapped == .text ? .words : .componentValue
    }

    /// The parameters of the fragment a `Fragment` node names; nil for any other node, or a fragment that isn't
    /// there.
    private func fragmentParameters(of node: Node) -> [Identifier: ValueType]? {
        guard node.type == .fragment, case .literal(.string(let text))? = node.properties["fragment"],
              let id = Identifier(rawValue: text)
        else { return nil }
        return project.fragments[id]?.value.parameters
    }
}
