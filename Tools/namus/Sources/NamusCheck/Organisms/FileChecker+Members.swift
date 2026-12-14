import NamusSyntax

// Declarations and their members (spec 8.4.1, 8.5.3, 8.5.7, 8.8): each declaration's scope, each state's type,
// refinement and initial value, each property's value, and the blocks of actions, handlers, alerts and regions.

extension FileChecker {
    /// The head words of the declarations a later revision defines (D2, D4 to D7).
    private static let laterDeclarations: [DeclarationKind: String] = [
        .package: "the `package` declaration", .test: "`test` declarations", .function: "`func` declarations",
        .model: "`model` declarations", .prompt: "`prompt` declarations"
    ]

    /// The members a later revision defines (D10, D11, D13 to D16), by kind.
    private static let laterMembers: [MemberKind: String] = [
        .derived: "`derived`", .event: "`event`", .preview: "`preview`", .uses: "the clause `uses`",
        .may: "the clause `may`", .must: "the clause `must`", .never: "the clause `never`", .example: "`example`",
        .says: "`says`", .gen: "`gen` regions"
    ]

    /// Checks one declaration's body.
    mutating func checkDeclaration(_ node: SyntaxNode) {
        guard let kind = DeclarationKind(node.kind) else { return }
        if let word = node.publicWord(in: tree) { reportLater("`public`", at: span(word)) }
        if let later = Self.laterDeclarations[kind] {
            let head = node.ownTokens.first { text($0) != "public" }
            reportLater(later, at: head.map(span) ?? node.span)
            return
        }
        declaration = [:]
        declarationKind = kind
        stateBounds = [:]
        switch kind {
        case .screen, .component: body(of: node, kind)
        case .app: manifest(node)
        case .endpoint: endpoint(node)
        default: break
        }
    }

    // MARK: - Screens and components

    /// The events of a screen, which its `on` handlers take (8.8.2).
    private static let screenEvents = ["appear", "disappear", "refresh"]

    /// The members a component has only in a later revision (D12).
    private static let laterComponentMembers: Set<MemberKind> = [.state, .source, .action, .alert, .handler]

    /// A screen's or a component's scope and members: first the names every member sees, then each member.
    private mutating func body(of node: SyntaxNode, _ kind: DeclarationKind) {
        let name = node.declaredName(in: tree).map(text) ?? ""
        var symbols = context.signatures.parameters[name] ?? []
        var members: [(node: SyntaxNode, kind: MemberKind)] = []
        for member in node.node(.memberBlock)?.nodes ?? [] {
            guard let memberKind = MemberTable.kind(of: member, in: tree) else { continue }
            let later = Self.laterMembers[memberKind] ?? (kind == .component
                && Self.laterComponentMembers.contains(memberKind) ? "this member in a component" : nil)
            if let later {
                if let first = member.tokens.first { reportLater(later, at: span(first)) }
                continue
            }
            members.append((member, memberKind))
            if let symbol = memberSymbol(member, memberKind) { symbols.append(symbol) }
        }
        declare(symbols)
        let scope = LocalScope()
        for member in members where member.kind == .state || member.kind == .source {
            guard let symbol = declaredSymbol(of: member.node) else { continue }
            stateValue(member.node, symbol, in: scope)
        }
        for member in members { self.member(member.node, member.kind, in: scope) }
    }

    /// The symbol a `state` or `source` member put in the declaration's scope, or nil when another took its name.
    private func declaredSymbol(of member: SyntaxNode) -> Symbol? {
        guard let name = member.ownTokens.first(where: { $0.kind == .name && !Self.memberWords.contains(text($0)) }),
              let symbol = declaration[text(name)], symbol.declaredAt == span(name) else { return nil }
        return symbol
    }

    /// One member of a screen or a component, other than a state's or a source's value.
    private mutating func member(_ member: SyntaxNode, _ kind: MemberKind, in scope: LocalScope) {
        switch kind {
        case .property: property(member, table: PropertyTables.screen, what: "a screen", in: scope)
        case .action:
            if let first = member.node(.parameters)?.nodes.first {
                reportLater("an action with parameters", at: first.span)
            }
            actionBlock(member.node(.block), in: scope)
        case .handler: handler(member, events: Self.screenEvents, of: "the screen", in: scope)
        case .alert: alert(member, in: scope)
        case .body, .bottom: viewBlock(member.node(.block), in: scope)
        case .toolbar: toolbarBlock(member.node(.block), in: scope)
        case .view: view(member, in: scope)
        default: break
        }
    }

    /// The words that open a member before its name.
    private static let memberWords: Set<String> = ["persist", "state", "source", "action", "alert"]

    /// The symbol a member puts in its declaration's scope, with its type.
    private mutating func memberSymbol(_ member: SyntaxNode, _ kind: MemberKind) -> Symbol? {
        guard let name = member.ownTokens.first(where: { $0.kind == .name && !Self.memberWords.contains(text($0)) })
        else { return nil }
        let resolution: Resolution
        var type: StaticType?
        switch kind {
        case .state:
            resolution = .state(text(name))
            type = member.node(.typeSpec).flatMap { spec in
                context.types.resolveSpec(spec, in: tree, marking: .required, allowsRefinement: true,
                                          into: &findings, model: &model)
            }
        case .source:
            resolution = .source(text(name))
            type = member.node(.typeSpec).flatMap { spec in
                context.types.resolveSpec(spec, in: tree, marking: .refused, allowsLoadable: true,
                                          into: &findings, model: &model)
            }
        case .action: resolution = .action(text(name))
        case .alert: resolution = .alert(text(name))
        default: return nil
        }
        return Symbol(text(name), resolution, type: type, at: span(name))
    }

    /// Puts `symbols` in the declaration's scope: N0318 for a name given twice, N1103 for one that hides a name of
    /// the language, the vocabulary or the project (8.4.4).
    private mutating func declare(_ symbols: [Symbol]) {
        declaration = [:]
        for symbol in symbols {
            guard let span = symbol.declaredAt else { continue }
            if declaration[symbol.name] != nil {
                report(.duplicateName, at: span, rule: "8.4.4", found: symbol.name,
                       "The declaration has `\(symbol.name)` already.")
                continue
            }
            if let hidden = hidden(symbol.name, in: LocalScope()) {
                report(.shadowedName, at: span, rule: "8.4.4", found: symbol.name,
                       "`\(symbol.name)` hides \(hidden), which is visible here. Choose another name.")
            }
            declaration[symbol.name] = symbol
        }
    }

    /// A state's refinement and initial value, or a source's value.
    private mutating func stateValue(_ member: SyntaxNode, _ symbol: Symbol, in scope: LocalScope) {
        let value = member.nodes.last.flatMap { $0.kind == .typeSpec ? nil : $0 }
        if case .source = symbol.resolution {
            if let value { sourceValue(value, in: scope) }
            return
        }
        let bounds = member.node(.typeSpec)?.node(.refinement).flatMap { refinement($0, of: symbol.type) }
        if let bounds { stateBounds[symbol.name] = bounds }
        guard let value, let type = symbol.type, let typed = self.value(value, expecting: type, in: scope) else {
            return
        }
        guard typed.isConstant else {
            report(.constantRequired, at: value.span, rule: "8.5.7", "A state's initial value is a constant: a "
                   + "literal, a case, or a list of them.")
            return
        }
        guard accept(typed, at: value, as: type, in: scope) else { return }
        if let bounds, !bounds.admits(value, in: tree) {
            report(.valueOutOfRange, at: value.span, rule: "8.5.3", step: .intermediateRepresentation,
                   "The initial value is outside the state's bounds, \(bounds.written).")
        }
    }

    /// A state's refinement (8.5.3): its bounds, or nil when it holds none; what is wrong with it is reported.
    private mutating func refinement(_ node: SyntaxNode, of type: StaticType?) -> Bounds? {
        switch Bounds.reading(node, of: type, in: tree) {
        case .success(let bounds)?:
            return bounds
        case .failure(let problem)?:
            report(problem.code, at: problem.span, rule: "8.5.3", step: problem.step, problem.message)
            return nil
        case nil:
            return nil
        }
    }

    /// A source's value: a call of an endpoint (8.8.6).
    private mutating func sourceValue(_ node: SyntaxNode, in scope: LocalScope) {
        guard node.kind == .callExpression, let calleeNode = node.nodes.first else {
            _ = value(node, in: scope)
            return
        }
        guard case .endpoint(let library, let name)? = callee(calleeNode, at: .sourceValue, in: scope),
              let endpoint = context.signatures.endpoints[library]?[name] else { return }
        let arguments = node.node(.arguments)
        checkArguments(arguments, of: endpoint.parameters.map(Self.labelled), forAtomOrComponent: false,
                       closing: arguments?.ownTokens.last.map(span) ?? calleeNode.span, in: scope)
    }

    /// An alert: its properties and its buttons' actions.
    private mutating func alert(_ node: SyntaxNode, in scope: LocalScope) {
        for item in node.node(.alertBlock)?.nodes ?? [] {
            if item.kind == .property {
                property(item, table: PropertyTables.alert, what: "an alert", in: scope)
            } else if item.kind == .alertButton {
                actionBlock(item.node(.block), in: scope)
            }
        }
    }

    // MARK: - The manifest

    /// The manifest: its properties, states and entries (8.8.1).
    private mutating func manifest(_ node: SyntaxNode) {
        declare(context.signatures.appStates)
        let scope = LocalScope()
        for member in node.node(.memberBlock)?.nodes ?? [] {
            switch member.kind {
            case .property:
                property(member, table: PropertyTables.manifest, what: "the manifest", in: scope)
            case .stateMember:
                if let symbol = declaredSymbol(of: member) { stateValue(member, symbol, in: scope) }
            case .entry:
                entry(member, in: scope)
            default:
                break
            }
        }
    }

    /// A manifest's entry: the properties of its word's table. A link's `url` sees the keys of its `params` (8.8.1).
    private mutating func entry(_ node: SyntaxNode, in scope: LocalScope) {
        guard let word = node.ownTokens.first, let table = PropertyTables.entries[text(word)] else { return }
        let properties = node.node(.propertyBlock)?.nodes.filter { $0.kind == .property } ?? []
        let inner = text(word) == EntryWord.link.rawValue ? scope.adding(linkParameters(properties)) : scope
        for property in properties {
            self.property(property, table: table, what: "a `\(text(word))` entry", in: inner)
        }
    }

    /// The parameters a link's `params` gives it (8.8.1): one for each key, an `id` or a `string` as its case says.
    private func linkParameters(_ properties: [SyntaxNode]) -> [Symbol] {
        guard let params = properties.last(where: { $0.ownTokens.first.map(text) == "params" })?.nodes.last,
              params.kind == .mapLiteral else { return [] }
        return params.nodes.compactMap { entry in
            guard entry.kind == .mapEntry, let key = entry.nodes.first.flatMap(stringToken),
                  let name = tree.value(ofString: key)?.plainText else { return nil }
            let type: StaticType = entry.nodes.last?.tokens.last.map(text) == "id" ? .id : .string
            return Symbol(name, .parameter(name), type: type, at: span(key))
        }
    }

    // MARK: - Endpoints

    /// An endpoint's properties, in the scope of its parameters (8.4.1, 8.8.5).
    private mutating func endpoint(_ node: SyntaxNode) {
        let library = SourceFileName(path: tree.source.path).base
        let name = node.declaredName(in: tree).map(text) ?? ""
        let parameters = context.signatures.endpoints[String(library)]?[name]?.parameters ?? []
        let scope = introducing(parameters, into: LocalScope())
        for property in node.node(.propertyBlock)?.nodes ?? [] where property.kind == .property {
            self.property(property, table: PropertyTables.endpoint, what: "an endpoint", in: scope)
        }
    }

    // MARK: - Properties

    /// A property's value, as its table says (8.8): an unknown property is N0402, with the table's names.
    mutating func property(
        _ node: SyntaxNode, table: [String: PropertyTables.Value], what: String, in scope: LocalScope
    ) {
        guard let name = node.ownTokens.first, let value = node.nodes.last else { return }
        guard let spec = table[text(name)] else {
            if text(name) == "componentTokens" {
                reportLater("`componentTokens`", at: span(name))
                return
            }
            reportUnknown(.unknownProperty, text(name), at: span(name), among: Array(table.keys),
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
        case .screenCall:
            screenCall(value, in: scope)
        case .screenName:
            screenName(value)
        case .map(let values):
            map(value, of: values, in: scope)
        case .record(let record):
            builtInRecord(value, record, in: scope)
        }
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
        let name = text(token)
        let parameters: [CallParameter]
        if context.scope.types[name]?.kind == .screen {
            parameters = (context.signatures.parameters[name] ?? []).map(Self.labelled)
        } else if let native = context.vocabulary.nativeScreens.first(where: { $0.id == name }) {
            parameters = native.parameters.map {
                CallParameter(name: $0.name, type: $0.type, isPositional: false, isRequired: $0.isRequired,
                              input: $0.input)
            }
        } else {
            reportUnknownScreen(name, at: span(token))
            return
        }
        model.resolutions[CheckedModel.NodeID(calleeNode, in: tree)] = .screen(name)
        let arguments = node.node(.arguments)
        checkArguments(arguments, of: parameters, forAtomOrComponent: false,
                       closing: arguments?.ownTokens.last.map(span) ?? span(token), in: scope)
    }

    /// A screen's name, written without arguments.
    private mutating func screenName(_ node: SyntaxNode) {
        guard node.kind == .nameExpression, let token = node.tokens.first else {
            _ = mismatch(node, "a screen's name")
            return
        }
        if context.scope.types[text(token)]?.kind != .screen { reportUnknownScreen(text(token), at: span(token)) }
    }

    /// N0301 about `name`, where a screen is taken (8.4.3).
    private mutating func reportUnknownScreen(_ name: String, at span: SourceSpan) {
        if global(name) != nil {
            report(.unknownScreen, at: span, rule: "8.9.1", found: name, "`\(name)` isn't a screen.")
            return
        }
        let screens = context.scope.types.values.filter { $0.kind == .screen }.map(\.name)
            + context.vocabulary.nativeScreens.map(\.id)
        reportUnknown(.unknownScreen, name, at: span, among: screens, "among the screens")
    }
}
