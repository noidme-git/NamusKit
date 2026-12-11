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
    // `FormulaContext.remotePaths`) and refuses it in every place that could decide what a person can reach: a
    // guard (`if`, `disabled`, `concealed`, `skeleton`) over a feature, a `ForEach` whose rows hold one, a
    // component's own value in a node that holds one, and, wherever it is, a state write or an argument to a
    // parameter, so it can't be carried somewhere else and decide there.

    /// Reports a remote value in a place where it could decide whether a person can reach a feature.
    mutating func reportRemoteGate(file: String, at pointer: JSONPointer) {
        report(
            .remoteSettingGatesFeature,
            file: file,
            at: pointer,
            """
            A remotely changed setting can't decide whether a person can navigate, open a link or use a \
            capability. Show it always, or decide in a new app version.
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

    /// Whether an action list, or a list it runs, navigates, opens a link or uses a capability.
    func containsFeature(_ actions: [Action], lists: [Identifier: [Action]], seen: Set<Identifier>) -> Bool {
        actions.contains { action in
            switch action.effect {
            case .push, .present, .selectTab: return true
            case .run(let name):
                guard !seen.contains(name), let list = lists[name] else { return false }
                return containsFeature(list, lists: lists, seen: seen.union([name]))
            default:
                if action.effect.capability != nil { return true }
                return [action.onSuccess, action.onFailure, action.onCompletion].contains {
                    containsFeature($0, lists: lists, seen: seen)
                }
            }
        }
    }

    /// Whether a node, or a fragment it inserts, runs an action that navigates, opens a link or uses a capability,
    /// following the screen's named `lists`. A fragment's own nodes run no named lists.
    func containsFeature(_ node: Node, lists: [Identifier: [Action]], seen: Set<Identifier>) -> Bool {
        if node.events.values.contains(where: { containsFeature($0, lists: lists, seen: []) })
            || node.accessibility.actions.contains(where: { containsFeature($0.actions, lists: lists, seen: []) }) {
            return true
        }
        if node.type == .fragment, case .literal(.string(let name))? = node.properties["fragment"],
           let id = Identifier(rawValue: name), !seen.contains(id), let fragment = project.fragments[id],
           containsFeature(fragment.value.body, lists: [:], seen: seen.union([id])) {
            return true
        }
        return node.containedNodes.contains { containsFeature($0, lists: lists, seen: seen) }
    }
}
