extension Linker {
    // MARK: The language's own components

    /// Checks a `ForEach` and returns the scope its content is checked in, with the element and its index.
    mutating func checkForEach(_ node: Node, in scope: NodeScope, at pointer: JSONPointer) -> NodeScope {
        let file = scope.file
        let props = pointer.appending("props")
        var content = scope
        checkUnknownProperties(node, allowed: ["items", "key", "as"], at: props, file: file)
        let name = elementName(of: node, file: file, at: props)

        var element = TypedValue(.any)
        var position = TypedValue(.integer)
        var reach = RemoteReach.none
        var readsChosenElement = false
        if case .formula(let items)? = node.properties["items"] {
            // Which rows a remote value chose is gated with the node (see `remoteGate(of:schema:in:)`); each row's
            // element is as remote as the list.
            reach = scope.formulas.remoteReach(of: items)
            // A list computed from an element a sensitive value chose is chosen with it, and so is all it binds.
            readsChosenElement = scope.formulas.readsChosenElement(items)
            if let list = check(items, in: scope.formulas, file: file, at: props.appending("items")) {
                // A row's place tells which elements were chosen; its element keeps its own sensitivity only for a
                // person's choice among the rows (see `FormulaContext.chosenElements`).
                position = TypedValue(.integer, isSensitive: list.isSensitive)
                switch list.type {
                case .list(let type): element = TypedValue(type, isSensitive: list.elementsAreSensitive)
                case .any: element = TypedValue(.any, isSensitive: list.elementsAreSensitive)
                case .optional(.list):
                    report(
                        .optionalNotProven,
                        file: file,
                        at: props.appending("items").appending("="),
                        "The list may be missing. Put the ForEach in a DataPhase's loaded slot, or check it with an if."
                    )
                default:
                    report(
                        .typeMismatch,
                        file: file,
                        at: props.appending("items").appending("="),
                        "ForEach's items is a list; this formula gives \(list.type)."
                    )
                }
            }
        } else {
            report(
                node.properties["items"] == nil ? .missingProperty : .typeMismatch,
                file: file,
                at: props.appending("items"),
                "ForEach's items is a formula giving a list."
            )
        }
        let isChosen = readsChosenElement || (position.isSensitive && !element.isSensitive)
        content.formulas = scope.formulas
            .binding(name.rawValue, to: element, reach: reach, isChosen: isChosen)
            .binding(EvaluationScope.Root.index.name, to: position, reach: reach, isChosen: readsChosenElement)
        if position.isSensitive || readsChosenElement { content.isInSensitiveRow = true }

        if case .formula(let key)? = node.properties["key"] {
            if let keyType = check(key, in: content.formulas, file: file, at: props.appending("key")) {
                switch table.concrete(keyType.type) {
                case .id, .string, .integer, .any: break
                default:
                    report(
                        .typeMismatch,
                        file: file,
                        at: props.appending("key").appending("="),
                        """
                        A ForEach's key is an element's id, string or integer, never missing, so each row keeps its \
                        identity; this gives \(keyType.type).
                        """
                    )
                }
            }
        } else {
            report(
                node.properties["key"] == nil ? .missingProperty : .typeMismatch,
                file: file,
                at: props.appending("key"),
                "ForEach's key is a formula giving each element's id, such as {\"=\": \"item.id\"}."
            )
        }
        return content
    }

    /// The name a `ForEach` binds each element to: its `as`, or `item`. Reports an `as` that isn't an identifier, or
    /// is one of the names a formula reserves, and gives `item` in its place.
    private mutating func elementName(of node: Node, file: String, at props: JSONPointer) -> Identifier {
        guard let value = node.properties["as"] else { return "item" }
        if case .literal(.string(let text)) = value, let identifier = Identifier(rawValue: text),
           !EvaluationScope.Root.reserved.contains(text) {
            return identifier
        }
        let reserved = EvaluationScope.Root.reserved.sorted().joined(separator: ", ")
        report(
            .invalidFormat,
            file: file,
            at: props.appending("as"),
            "as is an identifier that isn't one of the names a formula reserves (\(reserved))."
        )
        return "item"
    }

    /// Checks a `DataPhase` and returns the scopes of its slots: `loaded` and `empty` know the value is there, and
    /// `failed` knows the error is.
    mutating func checkDataPhase(
        _ node: Node,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) -> [Identifier: NodeScope] {
        let file = scope.file
        let props = pointer.appending("props")
        checkUnknownProperties(node, allowed: ["data"], at: props, file: file)
        guard case .literal(.string(let text))? = node.properties["data"] else {
            report(
                node.properties["data"] == nil ? .missingProperty : .constantRequired,
                file: file,
                at: props.appending("data"),
                "A DataPhase's data is the name of one of the screen's sources, as a literal."
            )
            return [:]
        }
        guard let name = Identifier(rawValue: text), let screen = scope.screen, screen.data[name] != nil else {
            report(
                .unknownSource,
                file: file,
                at: props.appending("data"),
                scope.screen == nil
                    ? "A fragment has no data of its own. Put the DataPhase in the screen, and pass the value in."
                    : "The screen has no data named \(text).",
                naming: text,
                among: scope.screen?.data.keys.map(\.rawValue) ?? []
            )
            return [:]
        }
        var loaded = scope
        loaded.formulas = scope.formulas.adding(["data.\(name).value"])
        var failed = scope
        failed.formulas = scope.formulas.adding(["data.\(name).error"])
        return ["loaded": loaded, "empty": loaded, "failed": failed]
    }

    /// Checks a `Fragment` node: the fragment it names, and its other properties as arguments to the fragment's
    /// parameters. Whether a remote value in an argument gates the node is decided where every node's is, by
    /// `remoteGate(of:schema:in:)`.
    mutating func checkFragmentNode(_ node: Node, in scope: NodeScope, at pointer: JSONPointer) {
        let file = scope.file
        let props = pointer.appending("props")
        guard case .literal(.string(let text))? = node.properties["fragment"] else {
            return report(
                node.properties["fragment"] == nil ? .missingProperty : .constantRequired,
                file: file,
                at: props.appending("fragment"),
                "A Fragment node names its fragment as a literal."
            )
        }
        guard let id = Identifier(rawValue: text), let fragment = project.fragments[id] else {
            return report(
                .unknownFragment,
                file: file,
                at: props.appending("fragment"),
                "No fragment in fragments/ is named \(text).",
                naming: text,
                among: project.fragments.keys.map(\.rawValue)
            )
        }
        inserts[scope.owner, default: [:]][id, default: 0] += 1
        if scope.isInSensitiveRow, !cyclicFragments.contains(id), runsActionsUnprompted(inFragment: id) {
            reportUnpromptedActions(file: file, at: pointer)
        }
        if scope.isGated, !cyclicFragments.contains(id), containsGuardedEffect(inFragment: id) {
            reportRemoteGate(file: file, at: pointer.appending("if"))
        }
        let arguments = fragmentArguments(of: node, file: file, at: props)
        let parameters = fragment.value.parameters.map { ParameterDeclaration($0.key, $0.value, isSensitive: true) }
        // A fragment's events aren't a person's choice among the rows that inserted it, so what a sensitive value
        // chose arrives there sensitive.
        let sensitive = checkArguments(
            arguments, against: parameters, in: scope.formulas.revealingChoices(), file: file, at: props, sink: nil
        )
        for name in sensitive {
            discoveredSensitive.insert(ParameterKey(owner: .fragment(id), name: name))
        }
        for name in scope.formulas.boundedArguments(arguments) {
            discoveredBoundedParameters.insert(ParameterKey(owner: .fragment(id), name: name))
        }
    }

    /// Whether a fragment's body, or a fragment it inserts, runs actions on an event a person doesn't trigger, such
    /// as `appear`. Like `containsGuardedEffect(inFragment:)`, it keeps the nodes still to look at in a list, not on
    /// the thread's stack, and enters each fragment once.
    func runsActionsUnprompted(inFragment id: Identifier) -> Bool {
        guard let fragment = project.fragments[id] else { return false }
        var entered: Set<Identifier> = [id]
        var pending = [fragment.value.body]
        while let node = pending.popLast() {
            let schema = vocabulary.components[node.type]
            let runsUnprompted = node.events.contains { event, actions in
                !actions.isEmpty && !(schema?.events.first { $0.name == event }?.isUserAction ?? false)
            }
            if runsUnprompted { return true }
            if let inserted = node.insertedFragment, let fragment = project.fragments[inserted],
               entered.insert(inserted).inserted {
                pending.append(fragment.value.body)
            }
            pending += node.containedNodes
        }
        return false
    }

    /// Reports actions an event a person doesn't trigger runs in a row a sensitive value decides (see
    /// `NodeScope.isInSensitiveRow`).
    mutating func reportUnpromptedActions(file: String, at pointer: JSONPointer) {
        report(
            .sensitiveFlow,
            file: file,
            at: pointer,
            """
            A sensitive value decides which rows this list shows, so how often an event a person doesn't trigger \
            runs here tells how many there are. Run the actions from a person's own action, or outside the ForEach.
            """
        )
    }

    /// A `Fragment` node's properties other than `fragment`, as the arguments to its parameters; reports any that
    /// isn't a literal or a formula.
    private mutating func fragmentArguments(
        of node: Node,
        file: String,
        at props: JSONPointer
    ) -> [Identifier: ArgumentValue] {
        var arguments: [Identifier: ArgumentValue] = [:]
        for (name, value) in node.properties where name != "fragment" {
            switch value {
            case .literal(let literal): arguments[name] = .literal(literal)
            case .formula(let formula): arguments[name] = .formula(formula)
            case .localized, .verbatim, .binding:
                report(
                    .typeMismatch,
                    file: file,
                    at: props.appending(name.rawValue),
                    "A fragment's parameters take a literal or a formula."
                )
            }
        }
        return arguments
    }
}
