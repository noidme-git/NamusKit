extension Linker {
    // MARK: Effects

    /// A `state.set`: declared state, a value that fits it, inside its range and length, and sensitive only into
    /// sensitive state.
    mutating func checkWrite(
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
        // State written from a value a remote value bounds is bounded too, so a later guard can't read it.
        if scope.formulas.remoteReach(of: argument) == .bounded {
            discoveredBoundedState.insert(StateKey(path, in: scope))
        }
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
        if case .string(let text) = value, text.unicodeScalars.count > maximumLength(of: declaration) {
            let bound = declaration.maximumLength == nil ? "state holds" : "\(path)'s maxLength"
            report(.valueOutOfRange, file: scope.file, at: valuePointer, "The text is longer than \(bound).")
        }
    }

    /// A push or a present: a screen that exists, and arguments that fit its parameters.
    mutating func checkNavigation(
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
            for name in scope.formulas.boundedArguments(arguments) {
                discoveredBoundedParameters.insert(ParameterKey(owner: .screen(screen), name: name))
            }
        }
    }

    /// A reload or a load-more: data the screen has, which pages when more is loaded.
    mutating func checkScreenSource(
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
                scope.screen == nil ? "A fragment has no data of its own." : "The screen has no data named \(name).",
                naming: name.rawValue,
                among: scope.screen?.data.keys.map(\.rawValue) ?? []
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

    /// An `api.send`: an endpoint that exists, and arguments its backend accepts; gives the endpoint's response, as
    /// sensitive as the endpoint says: sensitive unless it says it isn't, and then as sensitive as what was sent,
    /// since a backend may answer with what a person's data told it; its record fields as their types mark them. A
    /// renderer asks the same rule through `ValidatedApp.isResultSensitive(of:givenSensitiveArguments:)`.
    mutating func checkSend(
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
                "No data file has the endpoint \(name), written as <data file>.<endpoint>.",
                naming: name.rawValue,
                among: endpointNames
            )
            return nil
        }
        let allowsSensitive = manifest.value.backends[endpoint.backend]?.allowsSensitive ?? false
        let parameters = endpoint.parameters.map {
            ParameterDeclaration($0.key, $0.value, isSensitive: allowsSensitive)
        }
        let sensitive = checkArguments(
            arguments,
            against: parameters,
            in: scope.formulas,
            file: scope.file,
            at: pointer.appending("with"),
            sink: "the backend \(endpoint.backend)"
        )
        let isSensitive = endpoint.isResponseSensitive(sentSensitiveValue: !sensitive.isEmpty, readBy: .send)
        return TypedValue(table.checked(endpoint.response), isSensitive: isSensitive)
    }

    /// A link opened or shared: one the manifest declares, with arguments that fit it and aren't sensitive.
    mutating func checkLink(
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
                "The manifest has no link named \(name).",
                naming: name.rawValue,
                among: manifest.value.links.keys.map(\.rawValue)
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

    /// A capability: registered, with arguments that fit its parameters; gives its result, when it has one, as
    /// sensitive as its registration says, the rule a renderer asks through `ValidatedApp.isResultSensitive`.
    mutating func checkCapability(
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
                "No kit and nothing in the app's Swift registers \(name).",
                naming: name.rawValue,
                among: vocabulary.capabilities.keys.map(\.rawValue)
            )
            return nil
        }
        let sensitive = checkArguments(
            arguments,
            against: capability.parameters,
            in: scope.formulas,
            file: scope.file,
            at: pointer.appending("with"),
            sink: name.rawValue
        )
        let isSensitive = capability.resultSensitivity.isSensitive(givenSensitiveArguments: !sensitive.isEmpty)
        return capability.result.map { TypedValue(table.checked($0), isSensitive: isSensitive) }
    }
}

extension ContentReader {
    /// The value a literal gives for `type`, from a copy of the reader, or nil.
    func readOnce(_ literal: Literal, as type: ValueType) -> Value? {
        var reader = self
        return reader.read(literal, as: type)
    }
}
