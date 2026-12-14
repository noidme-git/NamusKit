/// Where a node or an action is: whose tree, which file, what its formulas may read, and whether a remotely changed
/// setting decides whether it's there.
struct NodeScope {
    let owner: Owner
    /// The screen, when the owner is one; a fragment has no state, data, alerts or named lists of its own.
    let screen: ScreenDefinition?
    let file: String
    var formulas: FormulaContext
    /// Whether a remote value decides whether what's in the scope is there (see `Linker.remoteGate(of:schema:in:)`). A
    /// gated scope holds no guarded effect (see `containsGuardedEffect`).
    var isGated = false
    /// Whether the node being checked may still bind state in its gated scope: true only when the gate is a remote
    /// value in the node's own component value, such as a limit, which bounds what its binding holds. The bound
    /// state is then followed as bounded by a remote value instead of refused.
    var bindsUnderRemoteLimit = false
    /// Whether the scope is in a row of a `ForEach` whose rows a sensitive value decides: a list a sensitive value
    /// chose or holds, or one computed from an element such a list gave, at any depth. How often an event a person
    /// doesn't trigger runs there, such as `appear`, tells how many rows there are, so only a person's own action runs
    /// actions there (see `Linker.checkForEach(_:in:at:)`).
    var isInSensitiveRow = false
}

extension Linker {
    // MARK: Screens and fragments

    /// Checks a screen: its parameters and state, its data, its title and search, its alerts, its named lists and
    /// events, and its body and bars.
    mutating func check(_ located: Located<ScreenDefinition>) {
        let screen = located.value
        let file = located.path
        nodeIDs = []
        foundHeader = screen.title != nil
        ownNodes[.screen(screen.id)] = 0

        checkDeclarations(of: screen, file: file)
        let dataContext = context(of: screen, includesData: false)
        var sensitive: Set<Identifier> = []
        for name in screen.data.keys.sorted() {
            guard let request = screen.data[name] else { continue }
            let pointer = JSONPointer.root.appending("data").appending(name.rawValue)
            let record = Self.sourceRecord(screen: screen.id, name: name)
            // The response to a request that sent a sensitive value is sensitive, whatever its source says.
            if checkDataRequest(request, in: dataContext, file: file, at: pointer) {
                table.records[record]?["value"]?.isSensitive = true
            }
            if table.records[record]?["value"]?.isSensitive == true { sensitive.insert(name) }
        }
        sensitiveData[screen.id] = sensitive
        let scope = NodeScope(owner: .screen(screen.id), screen: screen, file: file, formulas: context(of: screen))
        checkTitleAndSearch(of: screen, in: scope)
        checkAlerts(of: screen, in: scope)
        checkActions(of: screen, in: scope)
        checkBodyAndBars(of: screen, in: scope)
        if !foundHeader {
            report(
                .missingHeader,
                .warning,
                file: file,
                at: .root,
                "The screen has no title and no node marked isHeader, so VoiceOver has no heading to jump to."
            )
        }
    }

    /// The screen's parameter types, and its state: at most the limit, each declaration checked.
    private mutating func checkDeclarations(of screen: ScreenDefinition, file: String) {
        let root = JSONPointer.root
        for name in screen.parameters.keys.sorted() {
            if let type = screen.parameters[name] {
                checkDeclaredType(type, file: file, at: root.appending("params").appending(name.rawValue))
            }
        }
        if screen.state.count > limits.screenState {
            report(
                .outOfRange,
                file: file,
                at: root.appending("state"),
                "A screen declares at most \(limits.screenState) pieces of state."
            )
        }
        for key in screen.state.keys.sorted() {
            if let declaration = screen.state[key] {
                checkStateDeclaration(
                    declaration,
                    scope: .screen,
                    file: file,
                    at: root.appending("state").appending(key.rawValue)
                )
            }
        }
    }

    /// The screen's title, and its search: text kept in string state, and a prompt in words.
    private mutating func checkTitleAndSearch(of screen: ScreenDefinition, in scope: NodeScope) {
        if let title = screen.title {
            checkText(title, isRequired: false, in: scope, at: JSONPointer.root.appending("title"))
        }
        guard let search = screen.search else { return }
        let pointer = JSONPointer.root.appending("search")
        let bindPointer = pointer.appending("text").appending("bind")
        if let declaration = stateDeclaration(search.text, in: scope, at: bindPointer), declaration.type != .string {
            report(.typeMismatch, file: scope.file, at: bindPointer, "Search text is kept in state of type string.")
        }
        checkWords(search.prompt, in: scope.formulas, file: scope.file, at: pointer.appending("prompt"))
    }

    /// The screen's alerts: each title and message, and each option's words and actions.
    private mutating func checkAlerts(of screen: ScreenDefinition, in scope: NodeScope) {
        for name in screen.alerts.keys.sorted() {
            guard let alert = screen.alerts[name] else { continue }
            let pointer = JSONPointer.root.appending("alerts").appending(name.rawValue)
            checkText(alert.title, isRequired: true, in: scope, at: pointer.appending("title"))
            if let message = alert.message {
                checkText(message, isRequired: false, in: scope, at: pointer.appending("message"))
            }
            for (index, button) in alert.options.enumerated() {
                let buttonPointer = pointer.appending("buttons").appending(index)
                checkWords(button.title, in: scope.formulas, file: scope.file, at: buttonPointer.appending("title"))
                check(button.actions, isUserAction: true, depth: 1, in: scope, at: buttonPointer.appending("do"))
            }
        }
    }

    /// The screen's named lists, each run by a person's action unless an event runs it, and its own events.
    private mutating func checkActions(of screen: ScreenDefinition, in scope: NodeScope) {
        let root = JSONPointer.root
        let nonUser = nonUserLists[screen.id] ?? []
        for name in screen.actionLists.keys.sorted() {
            guard let actions = screen.actionLists[name] else { continue }
            check(
                actions,
                isUserAction: !nonUser.contains(name),
                depth: 1,
                in: scope,
                at: root.appending("actions").appending(name.rawValue)
            )
        }
        for event in ScreenDefinition.Event.allCases {
            guard let actions = screen.events[event] else { continue }
            check(
                actions,
                isUserAction: event.isUserAction,
                depth: 1,
                in: scope,
                at: root.appending("on").appending(event.rawValue)
            )
        }
    }

    /// The screen's toolbar items, body and bottom bar.
    private mutating func checkBodyAndBars(of screen: ScreenDefinition, in scope: NodeScope) {
        let root = JSONPointer.root
        for (index, item) in screen.toolbar.enumerated() {
            check(item.item, in: scope, at: root.appending("toolbar").appending(index).appending("item"))
        }
        check(screen.body, in: scope, at: root.appending("body"))
        if let bottomBar = screen.bottomBar {
            check(bottomBar, in: scope, at: root.appending("bottomBar"))
        }
    }

    mutating func check(_ located: Located<FragmentDefinition>) {
        let fragment = located.value
        let file = located.path
        nodeIDs = []
        ownNodes[.fragment(fragment.id)] = 0
        for name in fragment.parameters.keys.sorted() {
            if let type = fragment.parameters[name] {
                checkDeclaredType(type, file: file, at: JSONPointer.root.appending("params").appending(name.rawValue))
            }
        }
        // A fragment that inserts itself is reported once; checking its tree again would only repeat that.
        let scope = NodeScope(owner: .fragment(fragment.id), screen: nil, file: file, formulas: context(of: fragment))
        check(fragment.body, in: scope, at: JSONPointer.root.appending("body"))
    }

    // MARK: Data requests

    /// The parameters of a source, with whether each accepts a sensitive value.
    private func parameters(of source: DataDefinition.Source, in file: DataDefinition) -> [ParameterDeclaration] {
        switch source.origin {
        case .endpoint(let name):
            guard let endpoint = file.endpoints[name] else { return [] }
            let allowsSensitive = manifest.value.backends[endpoint.backend]?.allowsSensitive ?? false
            return endpoint.parameters.map { ParameterDeclaration($0.key, $0.value, isSensitive: allowsSensitive) }
        case .provider(let name):
            return vocabulary.providers[name]?.parameters ?? []
        case .socket, .bundled:
            return []
        }
    }

    /// Checks a screen's request of a source: a source that exists, arguments that fit its parameters, and, when it
    /// sends a sensitive value, a source that keeps nothing on disk, since what it gives back is as sensitive.
    ///
    /// - Returns: Whether the request sends a sensitive value.
    private mutating func checkDataRequest(
        _ request: ScreenDefinition.DataRequest,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) -> Bool {
        guard let (source, dataFile) = source(named: request.source) else {
            report(
                .unknownSource,
                file: file,
                at: pointer.appending("source"),
                "No data file has the source \(request.source), written as <data file>.<source>.",
                naming: request.source.rawValue,
                among: sourceNames
            )
            return false
        }
        let parameters = parameters(of: source, in: dataFile.value)
        let sensitive = checkArguments(
            request.arguments,
            against: parameters,
            in: context,
            file: file,
            at: pointer.appending("with"),
            sink: "the source \(request.source)"
        )
        // A source sensitive on its own is refused a disk cache where it's defined.
        if !sensitive.isEmpty, !source.isSensitive, source.cache?.storage == .disk {
            report(
                .sensitivePersisted,
                file: file,
                at: pointer.appending("with"),
                """
                This request sends a sensitive value, so what \(request.source) gives back is sensitive, and the \
                source keeps its values on disk. Keep its cache in memory, or send a value that isn't personal data.
                """
            )
        }
        return !sensitive.isEmpty
    }

    /// Checks arguments against parameters: every argument names one, every required one is given, each value fits,
    /// and a sensitive value goes only to a parameter that accepts one.
    ///
    /// - Returns: The names of the arguments whose values are sensitive.
    @discardableResult
    mutating func checkArguments(
        _ arguments: [Identifier: ArgumentValue],
        against parameters: [ParameterDeclaration],
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer,
        sink: String?
    ) -> Set<Identifier> {
        let byName = Dictionary(parameters.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var sensitive: Set<Identifier> = []
        for name in arguments.keys.sorted() {
            guard let argument = arguments[name] else { continue }
            let argumentPointer = pointer.appending(name.rawValue)
            guard let parameter = byName[name] else {
                report(
                    .parameterMismatch,
                    file: file,
                    at: argumentPointer,
                    """
                    There's no parameter named \(name). The parameters are: \
                    \(byName.keys.map(\.rawValue).sorted().joined(separator: ", ")).
                    """
                )
                continue
            }
            let (isValid, isSensitive) = checkArgument(
                argument,
                fits: parameter.type,
                in: context,
                file: file,
                at: argumentPointer
            )
            guard isValid, isSensitive else { continue }
            sensitive.insert(name)
            if let sink, !parameter.isSensitive {
                report(
                    .sensitiveFlow,
                    file: file,
                    at: argumentPointer,
                    """
                    This value is sensitive, and \(sink) doesn't accept sensitive values for \(name). Pass a value \
                    that isn't personal data, or use a parameter or backend that accepts it.
                    """
                )
            }
        }
        let missing = parameters.filter { !$0.type.isOptional && arguments[$0.name] == nil }.map(\.name.rawValue)
        if !missing.isEmpty {
            report(
                .parameterMismatch,
                file: file,
                at: pointer,
                "These parameters need a value: \(missing.sorted().joined(separator: ", "))."
            )
        }
        return sensitive
    }

    // MARK: State

    /// The declaration of the state a path names, reporting it when there's none.
    func declaration(of path: StatePath, in scope: NodeScope) -> StateDeclaration? {
        switch path.scope {
        case .app: manifest.value.state[path.key]
        case .screen: scope.screen?.state[path.key]
        }
    }

    @discardableResult
    mutating func stateDeclaration(
        _ path: StatePath,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) -> StateDeclaration? {
        if let declaration = declaration(of: path, in: scope) { return declaration }
        let message = path.scope == .screen && scope.screen == nil
            ? "A fragment has no screen state. Pass the value in as a parameter, or use app state."
            : "No state is declared as \(path)."
        let declared = manifest.value.state.keys.map { "app.\($0)" }
            + (scope.screen?.state.keys.map { "screen.\($0)" } ?? [])
        report(.unknownState, file: scope.file, at: pointer, message, naming: "\(path)", among: declared)
        return nil
    }

    // MARK: Text

    /// Checks a value a person reads: words, untranslated words, or a formula of type `string`, never a literal or a
    /// formula that's only a constant string, which no translation would reach.
    mutating func checkText(_ value: PropertyValue, isRequired: Bool, in scope: NodeScope, at pointer: JSONPointer) {
        switch value {
        case .localized(let text):
            checkWords(text, in: scope.formulas, file: scope.file, at: pointer)
        case .verbatim:
            break
        case .formula(let formula):
            guard
                let typed = check(
                    formula,
                    fits: .string,
                    isRequired: isRequired,
                    in: scope.formulas,
                    file: scope.file,
                    at: pointer
                )
            else { return }
            if case .stringLiteral = typed.type.unwrapped {
                report(
                    .textNeedsWords,
                    file: scope.file,
                    at: pointer.appending("="),
                    """
                    This formula only gives fixed text, which no translation reaches. Use {\"string\": \"…\"} for \
                    words, or {\"verbatim\": \"…\"} for a name that's the same in every language.
                    """
                )
            }
        case .literal(.string):
            report(
                .textNeedsWords,
                file: scope.file,
                at: pointer,
                """
                Text takes words: use {\"string\": \"…\"} for words, or {\"verbatim\": \"…\"} for a name that's the \
                same in every language.
                """
            )
        case .literal, .binding:
            report(
                .typeMismatch,
                file: scope.file,
                at: pointer,
                "Text takes words, untranslated words, or a formula of type string."
            )
        }
    }
}
