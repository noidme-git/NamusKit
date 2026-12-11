extension Linker {
    /// Checks an action list: each effect's references and arguments, the event that runs it, where sensitive values
    /// go, and what `then` and `catch` may read.
    ///
    /// - Parameters:
    ///   - isUserAction: Whether a person's own action runs the list, which capabilities that need one require.
    ///   - depth: How deeply the list sits in `then`, `catch` and `finally`, from 1.
    mutating func check(
        _ actions: [Action],
        isUserAction: Bool,
        depth: Int,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        if depth > limits.actionDepth {
            return report(
                .actionsTooDeep,
                file: scope.file,
                at: pointer,
                """
                Actions nest at most \(limits.actionDepth) deep in then, catch and finally. Move some into a named \
                list.
                """
            )
        }
        if actions.count > limits.actionsPerList {
            report(.outOfRange, file: scope.file, at: pointer, "A list has at most \(limits.actionsPerList) actions.")
        }
        for (index, action) in actions.enumerated() {
            check(action, isUserAction: isUserAction, depth: depth, in: scope, at: pointer.appending(index))
        }
    }

    private mutating func check(
        _ action: Action,
        isUserAction: Bool,
        depth: Int,
        in outer: NodeScope,
        at pointer: JSONPointer
    ) {
        var scope = outer
        checkCondition(of: action, in: &scope, at: pointer)
        checkTrigger(of: action, isUserAction: isUserAction, file: scope.file, at: pointer)
        let result = checkEffect(action.effect, in: scope, at: pointer)
        checkFollowUps(of: action, result: result, isUserAction: isUserAction, depth: depth, in: scope, at: pointer)
    }

    /// The action's `if`: a test whose facts hold in the action, and which gates it when it reads a remote value.
    private mutating func checkCondition(of action: Action, in scope: inout NodeScope, at pointer: JSONPointer) {
        if let condition = action.condition {
            check(
                condition,
                fits: .bool,
                isRequired: false,
                in: scope.formulas,
                file: scope.file,
                at: pointer.appending("if")
            )
            scope.formulas = scope.formulas.adding(FormulaTypeChecker.facts(of: condition.syntax))
            if scope.formulas.readsRemote(condition) { scope.isGated = true }
        }
        if scope.isGated, containsFeature([action], lists: scope.screen?.actionLists ?? [:], seen: []) {
            reportRemoteGate(file: scope.file, at: pointer)
        }
    }

    /// A capability the action uses, registered, and run only from a person's own action when it must be.
    private mutating func checkTrigger(of action: Action, isUserAction: Bool, file: String, at pointer: JSONPointer) {
        guard let capability = action.effect.capability else { return }
        useCapability(capability, file: file, at: pointer.appending("do"))
        guard requiresUserAction(capability), !isUserAction else { return }
        report(
            .userActionRequired,
            file: file,
            at: pointer.appending("do"),
            """
            \(capability) runs only from a person's own action, such as a tap, so it can't start from an \
            event like appear or change.
            """
        )
    }

    /// The effect's own parts; the type of what it gives to `then`, when it gives something.
    private mutating func checkEffect(
        _ effect: Action.Effect,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) -> TypedValue? {
        switch effect {
        case .setState(let path, let argument):
            checkWrite(path, argument, in: scope, at: pointer)
        case .resetState(let path):
            stateDeclaration(path, in: scope, at: pointer.appending("path"))
        case .push(let screen, let arguments), .present(let screen, let arguments, _):
            checkNavigation(to: screen, arguments, in: scope, at: pointer)
        case .back, .dismiss:
            break
        case .selectTab(let tab):
            checkTab(tab, file: scope.file, at: pointer.appending("tab"))
        case .showAlert(let alert):
            checkAlert(alert, in: scope, at: pointer.appending("alert"))
        case .reload(let source):
            checkScreenSource(source, isPaged: false, in: scope, at: pointer)
        case .loadMore(let source):
            checkScreenSource(source, isPaged: true, in: scope, at: pointer)
        case .chooseTheme(let theme):
            checkThemeChoice(theme, file: scope.file, at: pointer.appending("theme"))
        case .run(let name):
            checkActionList(name, in: scope, at: pointer.appending("actions"))
        case .send(let name, let arguments):
            return checkSend(name, arguments, in: scope, at: pointer)
        case .openLink(let link, let arguments), .share(.link(let link, let arguments)):
            checkLink(link, arguments, in: scope, at: pointer)
        case .share(.text(let text)):
            checkText(text, isRequired: true, in: scope, at: pointer.appending("text"))
        case .requestPermission:
            return TypedValue(.bool)
        case .capability(let name, let arguments):
            return checkCapability(name, arguments, in: scope, at: pointer)
        }
        return nil
    }

    /// `then`, `catch` and `finally`: only on an effect that finishes later, with the result or the error bound.
    private mutating func checkFollowUps(
        of action: Action,
        result: TypedValue?,
        isUserAction: Bool,
        depth: Int,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let followUps = [("then", action.onSuccess), ("catch", action.onFailure), ("finally", action.onCompletion)]
        guard Self.finishesLater(action.effect) else {
            for (key, actions) in followUps where !actions.isEmpty {
                report(
                    .unknownKey,
                    file: scope.file,
                    at: pointer.appending(key),
                    "\(action.effect.name) finishes at once, so it has no \(key). Put the actions after it in the list."
                )
            }
            return
        }
        var success = scope
        success.formulas = scope.formulas.binding(EvaluationScope.Root.result.name, to: result ?? TypedValue(.null))
        var failure = scope
        failure.formulas = scope.formulas.binding(
            EvaluationScope.Root.error.name,
            to: TypedValue(.record(Self.errorRecord))
        )
        check(
            action.onSuccess,
            isUserAction: isUserAction,
            depth: depth + 1,
            in: success,
            at: pointer.appending("then")
        )
        check(
            action.onFailure,
            isUserAction: isUserAction,
            depth: depth + 1,
            in: failure,
            at: pointer.appending("catch")
        )
        check(
            action.onCompletion,
            isUserAction: isUserAction,
            depth: depth + 1,
            in: scope,
            at: pointer.appending("finally")
        )
    }

    private mutating func checkTab(_ tab: Identifier, file: String, at pointer: JSONPointer) {
        guard case .tabs(let tabs) = manifest.value.navigation, tabs.contains(where: { $0.id == tab }) else {
            report(.unknownTab, file: file, at: pointer, "The app's navigation has no tab \(tab).")
            return
        }
    }

    private mutating func checkAlert(_ alert: Identifier, in scope: NodeScope, at pointer: JSONPointer) {
        guard scope.screen?.alerts[alert] == nil else { return }
        report(
            .unknownAlert,
            file: scope.file,
            at: pointer,
            scope.screen == nil
                ? "A fragment has no alerts. Show the alert from the screen."
                : "The screen has no alert named \(alert)."
        )
    }

    private mutating func checkThemeChoice(_ theme: Identifier, file: String, at pointer: JSONPointer) {
        guard !manifest.value.themes.choices.contains(theme) else { return }
        report(.unknownTheme, file: file, at: pointer, "The manifest's theme choices don't include \(theme).")
    }

    private mutating func checkActionList(_ name: Identifier, in scope: NodeScope, at pointer: JSONPointer) {
        guard scope.screen?.actionLists[name] == nil else { return }
        report(
            .unknownActionList,
            file: scope.file,
            at: pointer,
            scope.screen == nil
                ? "A fragment has no named lists. Run the list from the screen."
                : "The screen has no named list \(name)."
        )
    }

    /// Whether an effect finishes later, with a result or an error, so it may have `then`, `catch` and `finally`.
    static func finishesLater(_ effect: Action.Effect) -> Bool {
        switch effect {
        case .send, .capability, .requestPermission, .openLink, .share, .reload, .loadMore: true
        default: false
        }
    }

    /// Whether a capability runs only from a person's own action: every built-in one, and every registered one whose
    /// trigger says so. One that isn't registered is reported where it's used.
    private func requiresUserAction(_ name: QualifiedName) -> Bool {
        if Capability.builtInNames.contains(name) { return true }
        return vocabulary.capabilities[name]?.trigger != .anyEvent
    }

    // MARK: Effects

    private mutating func checkWrite(
        _ path: StatePath,
        _ argument: ArgumentValue,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        guard let declaration = stateDeclaration(path, in: scope, at: pointer.appending("path")) else { return }
        let valuePointer = pointer.appending("value")
        let (isValid, isSensitive) = checkArgument(
            argument,
            fits: declaration.type,
            in: scope.formulas,
            file: scope.file,
            at: valuePointer
        )
        guard isValid else { return }
        if isSensitive && !declaration.isSensitive {
            report(
                .sensitiveFlow,
                file: scope.file,
                at: valuePointer,
                """
                This value is sensitive, and \(path) isn't declared sensitive, so it could be kept or logged. Declare \
                the state sensitive.
                """
            )
        }
        guard case .literal(let literal) = argument, let value = contentReader.readOnce(literal, as: declaration.type)
        else { return }
        if let range = declaration.range, let number = Self.number(of: value), !range.contains(number) {
            report(.valueOutOfRange, file: scope.file, at: valuePointer, "The value is outside \(path)'s range.")
        }
        if let maximum = declaration.maximumLength, case .string(let text) = value,
           text.unicodeScalars.count > maximum {
            report(.valueOutOfRange, file: scope.file, at: valuePointer, "The text is longer than \(path)'s maxLength.")
        }
    }

    private mutating func checkNavigation(
        to screen: Identifier,
        _ arguments: [Identifier: ArgumentValue],
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        targets[scope.owner, default: []].insert(screen)
        guard let parameters = parameters(ofScreen: screen) else {
            return checkScreenExists(screen, file: scope.file, at: pointer.appending("screen"))
        }
        let list = parameters.map {
            ParameterDeclaration($0.key, $0.value.type, isSensitive: $0.value.acceptsSensitive)
        }
        let isNative = project.screens[screen] == nil
        let sensitive = checkArguments(
            arguments, against: list, in: scope.formulas, file: scope.file, at: pointer.appending("with"),
            sink: isNative ? "the native screen \(screen)" : nil
        )
        if !isNative {
            for name in sensitive { discoveredSensitive.insert(ParameterKey(owner: .screen(screen), name: name)) }
        }
    }

    private mutating func checkScreenSource(
        _ name: Identifier,
        isPaged: Bool,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let sourcePointer = pointer.appending("source")
        guard let screen = scope.screen, let request = screen.data[name] else {
            return report(
                .unknownSource,
                file: scope.file,
                at: sourcePointer,
                scope.screen == nil ? "A fragment has no data of its own." : "The screen has no data named \(name)."
            )
        }
        guard isPaged, let (source, _) = source(named: request.source) else { return }
        let pages = switch source.origin {
        case .endpoint: source.pageSize != nil
        case .provider(let provider): vocabulary.providers[provider]?.isPaged ?? false
        case .socket, .bundled: false
        }
        if !pages {
            report(
                .notOneOf,
                file: scope.file,
                at: sourcePointer,
                "\(request.source) doesn't page, so it has no more to load."
            )
        }
    }

    private mutating func checkSend(
        _ name: QualifiedName,
        _ arguments: [Identifier: ArgumentValue],
        in scope: NodeScope,
        at pointer: JSONPointer
    ) -> TypedValue? {
        guard let endpoint = endpoint(named: name) else {
            report(
                .unknownEndpoint,
                file: scope.file,
                at: pointer.appending("endpoint"),
                "No data file has the endpoint \(name), written as <data file>.<endpoint>."
            )
            return nil
        }
        let allowsSensitive = manifest.value.backends[endpoint.backend]?.allowsSensitive ?? false
        let parameters = endpoint.parameters.map {
            ParameterDeclaration($0.key, $0.value, isSensitive: allowsSensitive)
        }
        checkArguments(
            arguments,
            against: parameters,
            in: scope.formulas,
            file: scope.file,
            at: pointer.appending("with"),
            sink: "the backend \(endpoint.backend)"
        )
        return TypedValue(table.checked(endpoint.response))
    }

    private mutating func checkLink(
        _ name: Identifier,
        _ arguments: [Identifier: ArgumentValue],
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        guard let link = manifest.value.links[name] else {
            return report(
                .unknownLink,
                file: scope.file,
                at: pointer.appending("link"),
                "The manifest has no link named \(name)."
            )
        }
        let parameters = link.parameters.map { name, kind in
            ParameterDeclaration(name, kind == .id ? .id : .string, isSensitive: false)
        }
        checkArguments(
            arguments,
            against: parameters,
            in: scope.formulas,
            file: scope.file,
            at: pointer.appending("with"),
            sink: "a link, which leaves the app,"
        )
    }

    private mutating func checkCapability(
        _ name: QualifiedName,
        _ arguments: [Identifier: ArgumentValue],
        in scope: NodeScope,
        at pointer: JSONPointer
    ) -> TypedValue? {
        guard let capability = vocabulary.capabilities[name] else {
            report(
                .capabilityNotRegistered,
                file: scope.file,
                at: pointer.appending("do"),
                "No kit and nothing in the app's Swift registers \(name)."
            )
            return nil
        }
        checkArguments(
            arguments,
            against: capability.parameters,
            in: scope.formulas,
            file: scope.file,
            at: pointer.appending("with"),
            sink: name.rawValue
        )
        return capability.result.map { TypedValue(table.checked($0)) }
    }
}

extension ContentReader {
    /// The value a literal gives for `type`, from a copy of the reader, or nil.
    func readOnce(_ literal: Literal, as type: ValueType) -> Value? {
        var reader = self
        return reader.read(literal, as: type)
    }
}
