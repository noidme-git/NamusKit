extension Linker {
    // MARK: Modifiers and accessibility

    mutating func checkModifiers(_ modifiers: Node.Modifiers, in scope: NodeScope, at pointer: JSONPointer) {
        let file = scope.file
        if let surface = modifiers.surface {
            let surfacePointer = pointer.appending("surface")
            switch surface {
            case .literal(.string(let role)):
                if !Node.Modifiers.surfaceRoles.contains(role) {
                    report(
                        .notOneOf,
                        file: file,
                        at: surfacePointer,
                        "A surface is one of the theme's roles: \(Node.Modifiers.surfaceRoles.joined(separator: ", "))."
                    )
                }
            case .formula(let formula):
                if let value = check(formula, in: scope.formulas, file: file, at: surfacePointer),
                   !table.isAssignable(value.type.unwrapped, to: .enumeration(Self.surfaceRoles)) {
                    report(
                        .typeMismatch,
                        file: file,
                        at: surfacePointer.appending("="),
                        "A surface formula gives one of the theme's roles, such as 'card'."
                    )
                }
            default:
                report(
                    .typeMismatch,
                    file: file,
                    at: surfacePointer,
                    "A surface is a role's name or a formula choosing one."
                )
            }
        }
        for (key, flag) in [
            ("disabled", modifiers.disabled), ("concealed", modifiers.concealed), ("skeleton", modifiers.skeleton)
        ] {
            guard let flag else { continue }
            switch flag {
            case .literal(.bool): break
            case .formula(let formula):
                check(
                    formula,
                    fits: .bool,
                    isRequired: false,
                    in: scope.formulas,
                    file: file,
                    at: pointer.appending(key)
                )
            default:
                report(
                    .typeMismatch,
                    file: file,
                    at: pointer.appending(key),
                    "\(key) is true, false, or a formula of type bool."
                )
            }
        }
    }

    mutating func checkAccessibility(
        _ node: Node,
        schema: ComponentSchema,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let accessibility = node.accessibility
        let a11y = pointer.appending("a11y")
        for (key, value) in [
            ("label", accessibility.label), ("hint", accessibility.hint), ("value", accessibility.value)
        ] {
            if let value { checkText(value, isRequired: false, in: scope, at: a11y.appending(key)) }
        }
        for (index, action) in accessibility.actions.enumerated() {
            let actionPointer = a11y.appending("actions").appending(index)
            checkText(action.name, isRequired: true, in: scope, at: actionPointer.appending("name"))
            check(action.actions, isUserAction: true, depth: 1, in: scope, at: actionPointer.appending("do"))
        }
        guard case .required(let property) = schema.accessibleName, !accessibility.isHidden,
              accessibility.label == nil, property.flatMap({ node.properties[$0] }) == nil else { return }
        let source = property.map { "its \($0) or " } ?? ""
        report(
            .missingAccessibleName,
            file: scope.file,
            at: pointer,
            "VoiceOver needs a name for this \(node.type): give \(source)a11y.label, or a11y.hidden if it's decoration."
        )
    }

    // MARK: Remote settings

    // A remote value is only ever shown. The validator follows it by the paths a formula reads (see
    // `FormulaContext.remotePaths`), and by control flow, which `remoteGate(of:schema:in:)` decides for every node:
    // a guard that reads one, a property that picks between a node and its fallback, or a component's own non-text
    // value (such as which rows a `ForEach` lists) makes a gated scope, as an action's `if` does for the action. A
    // gated scope holds no guarded effect: nothing that navigates, opens a link or uses a capability, and nothing that
    // writes state, which a later guard could read. Named lists, alerts and fragments are followed to what they run.
    // A value a remote value chose is refused in a state write or an argument, so it can't be carried somewhere else
    // and decide there. A value it only bounds, as a remote limit bounds the state a control binds, is followed
    // instead: into the state written from it and the parameters given it, where it gates as a remote value does.

    /// A named part a search for guarded effects has entered, so a cycle of lists, alerts or fragments ends.
    enum EffectSource: Hashable {
        /// One of the screen's named action lists.
        case list(Identifier)
        /// One of the screen's alerts.
        case alert(Identifier)
        /// A fragment a node inserts.
        case fragment(Identifier)
    }

    /// Reports a remote value in a place where it could decide whether a person can reach a feature.
    mutating func reportRemoteGate(file: String, at pointer: JSONPointer) {
        report(
            .remoteSettingGatesFeature,
            file: file,
            at: pointer,
            """
            A remotely changed setting can't decide whether a person can navigate, open a link, use a capability or \
            change state. Show it always, or decide in a new app version.
            """
        )
    }

    /// Reports a remote value written to state or passed to a parameter, where it would leave the places it's
    /// followed in.
    mutating func reportRemoteCarried(file: String, at pointer: JSONPointer) {
        report(
            .remoteSettingGatesFeature,
            file: file,
            at: pointer,
            """
            A remotely changed setting is only shown: it can't be written to state or passed as an argument, where \
            it could decide later what a person can reach. Read it from settings where it's shown.
            """
        )
    }

    /// Whether an action list, or a list it runs or an alert it shows, has an effect a remote value can't guard:
    /// navigating, opening a link, using a capability, or writing state.
    ///
    /// - Parameters:
    ///   - screen: The screen whose named lists and alerts are followed; nil in a fragment, which has none.
    ///   - visited: The lists, alerts and fragments already entered.
    func containsGuardedEffect(
        _ actions: [Action],
        in screen: ScreenDefinition?,
        visited: Set<EffectSource> = []
    ) -> Bool {
        actions.contains { action in
            switch action.effect {
            case .push, .present, .selectTab, .setState, .resetState:
                return true
            case .run(let name):
                guard !visited.contains(.list(name)), let list = screen?.actionLists[name] else { return false }
                return containsGuardedEffect(list, in: screen, visited: visited.union([.list(name)]))
            case .showAlert(let name):
                guard !visited.contains(.alert(name)), let alert = screen?.alerts[name] else { return false }
                let inside = visited.union([.alert(name)])
                return alert.options.contains { containsGuardedEffect($0.actions, in: screen, visited: inside) }
            default:
                if action.effect.capability != nil { return true }
                return [action.onSuccess, action.onFailure, action.onCompletion].contains {
                    containsGuardedEffect($0, in: screen, visited: visited)
                }
            }
        }
    }

    /// Whether a node, what it holds, or a fragment it inserts has an effect a remote value can't guard: an action
    /// with one, or a property bound to state, which writes it.
    ///
    /// - Parameters:
    ///   - screen: The screen whose named lists and alerts the node's actions follow; nil in a fragment.
    ///   - visited: The lists, alerts and fragments already entered.
    func containsGuardedEffect(
        _ node: Node,
        in screen: ScreenDefinition?,
        visited: Set<EffectSource> = []
    ) -> Bool {
        if node.properties.values.contains(where: \.isBinding)
            || node.events.values.contains(where: { containsGuardedEffect($0, in: screen, visited: visited) })
            || node.accessibility.actions.contains(where: {
                containsGuardedEffect($0.actions, in: screen, visited: visited)
            }) {
            return true
        }
        if node.type == .fragment, case .literal(.string(let name))? = node.properties["fragment"],
           let id = Identifier(rawValue: name), !visited.contains(.fragment(id)), let fragment = project.fragments[id],
           containsGuardedEffect(fragment.value.body, in: nil, visited: visited.union([.fragment(id)])) {
            return true
        }
        return node.containedNodes.contains { containsGuardedEffect($0, in: screen, visited: visited) }
    }
}

extension PropertyValue {
    /// Whether the value is a two-way binding to state.
    var isBinding: Bool {
        if case .binding = self { true } else { false }
    }

    /// The formulas the value computes: the formula itself, or the arguments of its words.
    var formulas: [Formula] {
        switch self {
        case .formula(let formula):
            [formula]
        case .localized(let text):
            text.arguments.compactMap { if case .formula(let formula) = $0 { formula } else { nil } }
        case .literal, .verbatim, .binding:
            []
        }
    }
}
