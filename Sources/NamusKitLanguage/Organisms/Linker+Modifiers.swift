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

    /// Whether a formula reads a setting that can change remotely.
    func readsRemoteSetting(_ formula: Formula) -> Bool {
        formula.paths.contains { path in
            remoteSettings.contains { key in path == "settings.\(key)" || path.hasPrefix("settings.\(key).") }
        }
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

    /// Whether a node, or a fragment it inserts, runs an action that navigates, opens a link or uses a capability.
    func containsFeature(_ node: Node, seen: Set<Identifier>) -> Bool {
        if node.events.values.contains(where: { containsFeature($0, lists: [:], seen: []) })
            || node.accessibility.actions.contains(where: { containsFeature($0.actions, lists: [:], seen: []) }) {
            return true
        }
        if node.type == .fragment, case .literal(.string(let name))? = node.properties["fragment"],
           let id = Identifier(rawValue: name), !seen.contains(id), let fragment = project.fragments[id],
           containsFeature(fragment.value.body, seen: seen.union([id])) {
            return true
        }
        return node.containedNodes.contains { containsFeature($0, seen: seen) }
    }
}
