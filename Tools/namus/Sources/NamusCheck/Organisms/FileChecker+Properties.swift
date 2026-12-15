import NamusSyntax

// Properties (spec 8.8): the tables' values, a property given twice, the required ones, and the values a table
// gives a kind of its own: maps, URLs, providers, built-in records and screens.

extension FileChecker {
    /// The properties `nodes` of a declaration or an entry, each checked against `table` (8.8): one the table
    /// doesn't have is N0402, with the table's names, and a second one of a name N1104, at its name. Gives the first
    /// one of each name, in order.
    mutating func properties(
        _ nodes: [SyntaxNode], table: PropertyTables.Table, what: String, in scope: LocalScope
    ) -> GivenProperties {
        var given = GivenProperties()
        for node in nodes where node.kind == .property {
            guard let name = node.ownTokens.first else { continue }
            if !given.add(text(name), node) {
                report(.givenTwice, at: span(name), rule: "8.8", found: text(name),
                       "\(what.prefix(1).uppercased() + what.dropFirst()) has `\(text(name))` already. Remove one.")
            }
            property(node, table: table, what: what, in: scope)
        }
        return given
    }

    /// N0403 at `name`, the span of the declaration's or the entry's name, for each property of `required` that
    /// `given` lacks (8.8).
    mutating func requireProperties(_ required: [String], of given: GivenProperties, at name: SourceSpan,
                                    rule: String, what: String) {
        for property in required where given.node(property) == nil {
            report(.missingProperty, at: name, rule: rule, found: property,
                   "\(what.prefix(1).uppercased() + what.dropFirst()) has no `\(property)`. Add it.")
        }
    }

    /// A property's value, as its table says (8.8): an unknown property is N0402, with the table's names.
    private mutating func property(
        _ node: SyntaxNode, table: PropertyTables.Table, what: String, in scope: LocalScope
    ) {
        guard let name = node.ownTokens.first, let value = node.nodes.last else { return }
        guard let spec = table.values[text(name)] else {
            reportUnknown(.unknownProperty, text(name), at: span(name), among: Array(table.values.keys),
                          "among the properties of \(what)")
            return
        }
        switch spec {
        case .typed(let type, let constant):
            guard let typed = self.value(value, expecting: type, in: scope) else { return }
            if constant, !typed.isConstant {
                report(.constantRequired, at: value.span, rule: "8.5.7", "This property takes a constant.")
                return
            }
            _ = accept(typed, at: value, as: type, in: scope)
        case .stringLiteral:
            _ = place(value, as: .string, in: scope)
        case .url:
            url(value, in: scope)
        case .stringLiterals:
            _ = place(value, as: .list(.string), in: scope)
        case .named(let what):
            stringName(value, what)
        case .namedList(let what):
            stringNames(value, what)
        case .rootScreen:
            rootScreen(value)
        case .screenName:
            screenName(value)
        case .map(let values):
            map(value, of: values, in: scope)
        case .record(let record):
            builtInRecord(value, record, in: scope)
        case .later(let construct):
            reportLater(construct, at: span(name))
        }
    }

    /// A list literal of names given by strings, each as ``stringName(_:_:)`` checks it.
    private mutating func stringNames(_ node: SyntaxNode, _ what: StringName) {
        guard node.kind == .listLiteral else {
            _ = mismatch(node, "a list of string literals")
            return
        }
        for element in node.nodes { stringName(element, what) }
    }

    /// A name given by a string (8.4.3): a string literal with no interpolation, whose value is one of the names of
    /// `what`. Another value is `what`'s code at the literal, with the names as candidates when `what` has them.
    mutating func stringName(_ node: SyntaxNode, _ what: StringName) {
        guard let name = plainString(node) else {
            _ = mismatch(node, "a string literal with no interpolation")
            return
        }
        let names = switch what {
        case .theme: context.signatures.themes
        case .themeChoice: context.signatures.themeChoices
        case .provider: context.vocabulary.providers
        case .settingsFile: context.signatures.settingsFile.map { [$0] } ?? []
        }
        guard !names.contains(name) else { return }
        reportUnknown(what.code, name, at: node.span, rule: what.rule, among: what.hasCandidates ? names : [],
                      what.place)
    }

    /// A map literal (8.8.1, 8.8.5): each key a string literal, each value as the table says.
    private mutating func map(_ node: SyntaxNode, of values: PropertyTables.MapValue, in scope: LocalScope) {
        guard node.kind == .mapLiteral else {
            _ = mismatch(node, "a map literal")
            return
        }
        for entry in node.nodes where entry.kind == .mapEntry && entry.nodes.count == 2 {
            let (key, value) = (entry.nodes[0], entry.nodes[1])
            guard stringToken(key) != nil else {
                _ = mismatch(key, "a string literal")
                continue
            }
            switch values {
            case .linkParameter:
                _ = place(value, as: .builtInEnumeration(.linkParameter), in: scope)
            case .queryValue:
                queryValue(value, in: scope)
            case .parameterName:
                guard value.kind == .nameExpression, let token = value.tokens.first else {
                    _ = mismatch(value, "the name of a parameter")
                    continue
                }
                if parameterName(text(token), at: span(token), in: scope) {
                    model.resolutions[CheckedModel.NodeID(value, in: tree)] = .parameter(text(token))
                }
            }
        }
    }

    /// The string literal token `node` is, if it is one.
    func stringToken(_ node: SyntaxNode) -> Token? {
        guard node.kind == .literalExpression, let token = node.tokens.first,
              token.kind == .stringLiteral || token.kind == .blockStringLiteral else { return nil }
        return token
    }

    /// The value of the string literal `node` is, when it is one with no interpolation.
    func plainString(_ node: SyntaxNode) -> String? {
        stringToken(node).flatMap { tree.value(ofString: $0)?.plainText }
    }

    /// A value of an endpoint's `query` (8.8.5): a fixed string, or one interpolation that names a parameter.
    private mutating func queryValue(_ node: SyntaxNode, in scope: LocalScope) {
        guard let token = stringToken(node), let value = tree.value(ofString: token) else {
            _ = mismatch(node, "a string literal")
            return
        }
        guard value.plainText == nil else { return }
        guard value.parts.count == 1, case .interpolation(let path, let range) = value.parts[0] else {
            report(.invalidFormat, at: span(token), rule: "8.8.5", "A query value is a fixed string, or one "
                   + "interpolation that names a parameter, such as `\"{page}\"`.")
            return
        }
        parameterName(path, at: tree.source.span(range), in: scope)
    }

    /// A link's `url` or an endpoint's `path` (8.8.1, 8.8.5): a string literal whose interpolations each name a
    /// parameter.
    private mutating func url(_ node: SyntaxNode, in scope: LocalScope) {
        guard let token = stringToken(node), let value = tree.value(ofString: token) else {
            _ = mismatch(node, "a string literal")
            return
        }
        for case .interpolation(let path, let range) in value.parts {
            parameterName(path, at: tree.source.span(range), in: scope)
        }
    }

    /// Whether `name`, in a link's `url` or an endpoint's `path`, `query` or `body`, names a parameter, which `scope`
    /// holds (8.8.1, 8.8.5): N0407 with the parameters as candidates when it doesn't.
    @discardableResult
    mutating func parameterName(_ name: String, at span: SourceSpan, in scope: LocalScope) -> Bool {
        guard let symbol = lookup(name, in: scope), case .parameter = symbol.resolution else {
            reportUnknown(.unknownName, name, at: span, among: scope.names, "among the parameters")
            return false
        }
        return true
    }

    /// A call of a built-in record, its fields labelled (8.5.1).
    private mutating func builtInRecord(_ node: SyntaxNode, _ record: BuiltInRecord, in scope: LocalScope) {
        guard node.kind == .callExpression, let calleeNode = node.nodes.first,
              calleeNode.tokens.count == 1, calleeNode.tokens.first.map(text) == record.rawValue else {
            _ = mismatch(node, "`\(record.rawValue)(…)`")
            return
        }
        let fields = (PropertyTables.records[record] ?? []).map {
            CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: record != .cache,
                          input: $0.name == "text" ? .binding : $0.isConstant ? .constant : .value)
        }
        let arguments = node.node(.arguments)
        checkArguments(arguments, of: fields, forAtomOrComponent: false,
                       closing: arguments?.ownTokens.last.map(span) ?? calleeNode.span, in: scope)
    }

    /// A screen call (8.9.1): a screen of the project or a native screen, with its arguments.
    mutating func screenCall(_ node: SyntaxNode, in scope: LocalScope) {
        guard node.kind == .callExpression, let calleeNode = node.nodes.first, calleeNode.kind == .nameExpression,
              let token = calleeNode.tokens.first else {
            _ = mismatch(node, "a call of a screen, such as `Home()`")
            return
        }
        guard let parameters = screen(calleeNode) else { return }
        let arguments = node.node(.arguments)
        checkArguments(arguments, of: parameters, forAtomOrComponent: false,
                       closing: arguments?.ownTokens.last.map(span) ?? span(token), in: scope)
    }

    /// A root (8.8.1): a call, with no arguments, of a screen with no parameters, which is shown with none. Any other
    /// call is N0401 at the value.
    private mutating func rootScreen(_ node: SyntaxNode) {
        let form = "a call, with no arguments, of a screen with no parameters, such as `Home()`"
        guard node.kind == .callExpression, let calleeNode = node.nodes.first, calleeNode.kind == .nameExpression
        else {
            _ = mismatch(node, form)
            return
        }
        guard let parameters = screen(calleeNode) else { return }
        let arguments = node.node(.arguments)?.nodes.filter { $0.kind == .argument } ?? []
        if !arguments.isEmpty || !parameters.isEmpty {
            _ = mismatch(node, form)
        }
    }

    /// A screen's name, written without arguments.
    private mutating func screenName(_ node: SyntaxNode) {
        guard node.kind == .nameExpression, node.tokens.count == 1 else {
            _ = mismatch(node, "a screen's name")
            return
        }
        _ = screen(node)
    }

    /// The parameters of the screen the name `node` names, whose resolution the model keeps; nil, after N0301, when
    /// it names none.
    mutating func screen(_ node: SyntaxNode) -> [CallParameter]? {
        guard let token = node.tokens.first else { return nil }
        guard let screen = screen(named: text(token)) else {
            reportUnknownScreen(text(token), at: span(token))
            return nil
        }
        model.resolutions[CheckedModel.NodeID(node, in: tree)] = screen.resolution
        return screen.parameters
    }

    /// The screen `name` names where 8.9.1 takes one, of the project or native, with its parameters; nil when there
    /// is none.
    func screen(named name: String) -> (resolution: Resolution, parameters: [CallParameter])? {
        if context.scope.types[name]?.kind == .screen {
            return (.screen(name), parameters(of: context.signatures.parameters[name] ?? []))
        }
        guard let native = context.vocabulary.nativeScreen(named: name) else { return nil }
        return (.nativeScreen(native.id), native.parameters.map {
            CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: $0.isRequired,
                          input: $0.input, sink: Self.sink(of: $0))
        })
    }

    /// N0301 about `name`, where a screen is taken (8.4.3).
    private mutating func reportUnknownScreen(_ name: String, at span: SourceSpan) {
        if global(name) != nil {
            report(.unknownScreen, at: span, rule: "8.9.1", found: name, "`\(name)` isn't a screen.")
            return
        }
        let screens = context.scope.types.values.filter { $0.kind == .screen }.map(\.name)
            + context.vocabulary.nativeScreens.map(\.typeName)
        reportUnknown(.unknownScreen, name, at: span, among: screens, "among the screens")
    }
}
