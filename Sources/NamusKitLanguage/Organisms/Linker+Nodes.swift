/// Where a node or an action is: whose tree, which file, what its formulas may read, and whether a remotely changed
/// setting decides whether it's there.
struct NodeScope {
    let owner: Owner
    /// The screen, when the owner is one; a fragment has no state, data, alerts or named lists of its own.
    let screen: ScreenDefinition?
    let file: String
    var formulas: FormulaContext
    /// Whether an `if` or `disabled` above reads a setting that can change remotely.
    var isGated = false
}

extension Linker {
    // MARK: Screens and fragments

    mutating func check(_ located: Located<ScreenDefinition>) {
        let screen = located.value
        let file = located.path
        let root = JSONPointer.root
        nodeIDs = []
        foundHeader = screen.title != nil
        ownNodes[.screen(screen.id)] = 0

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

        let dataContext = context(of: screen, includesData: false)
        for name in screen.data.keys.sorted() {
            guard let request = screen.data[name] else { continue }
            checkDataRequest(request, in: dataContext, file: file, at: root.appending("data").appending(name.rawValue))
        }

        let scope = NodeScope(owner: .screen(screen.id), screen: screen, file: file, formulas: context(of: screen))
        if let title = screen.title {
            checkText(title, isRequired: false, in: scope, at: root.appending("title"))
        }
        if let search = screen.search {
            let pointer = root.appending("search")
            let bindPointer = pointer.appending("text").appending("bind")
            let declaration = stateDeclaration(search.text, in: scope, at: bindPointer)
            if let declaration, declaration.type != .string {
                report(
                    .typeMismatch,
                    file: file,
                    at: bindPointer,
                    "Search text is kept in state of type string."
                )
            }
            checkWords(search.prompt, in: scope.formulas, file: file, at: pointer.appending("prompt"))
        }
        for name in screen.alerts.keys.sorted() {
            guard let alert = screen.alerts[name] else { continue }
            let pointer = root.appending("alerts").appending(name.rawValue)
            checkText(alert.title, isRequired: true, in: scope, at: pointer.appending("title"))
            if let message = alert.message {
                checkText(message, isRequired: false, in: scope, at: pointer.appending("message"))
            }
            for (index, button) in alert.buttons.enumerated() {
                let buttonPointer = pointer.appending("buttons").appending(index)
                checkWords(button.title, in: scope.formulas, file: file, at: buttonPointer.appending("title"))
                check(button.actions, isUserAction: true, depth: 1, in: scope, at: buttonPointer.appending("do"))
            }
        }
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
        for (index, item) in screen.toolbar.enumerated() {
            check(item.item, in: scope, at: root.appending("toolbar").appending(index).appending("item"))
        }
        check(screen.body, in: scope, at: root.appending("body"))
        if let bottomBar = screen.bottomBar {
            check(bottomBar, in: scope, at: root.appending("bottomBar"))
        }
        if !foundHeader {
            report(
                .missingHeader,
                .warning,
                file: file,
                at: root,
                "The screen has no title and no node marked isHeader, so VoiceOver has no heading to jump to."
            )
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
    private func parameters(of source: DataDefinition.Source, in file: DataDefinition) -> [Parameter] {
        switch source.origin {
        case .endpoint(let name):
            guard let endpoint = file.endpoints[name] else { return [] }
            let allowsSensitive = manifest.value.backends[endpoint.backend]?.allowsSensitive ?? false
            return endpoint.parameters.map { Parameter($0.key, $0.value, isSensitive: allowsSensitive) }
        case .provider(let name):
            return vocabulary.providers[name]?.parameters ?? []
        case .socket, .bundled:
            return []
        }
    }

    private mutating func checkDataRequest(
        _ request: ScreenDefinition.DataRequest,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) {
        guard let (source, dataFile) = source(named: request.source) else {
            return report(
                .unknownSource,
                file: file,
                at: pointer.appending("source"),
                "No data file has the source \(request.source), written as <data file>.<source>."
            )
        }
        let parameters = parameters(of: source, in: dataFile.value)
        checkArguments(
            request.arguments,
            against: parameters,
            in: context,
            file: file,
            at: pointer.appending("with"),
            sink: "the source \(request.source)"
        )
    }

    /// Checks arguments against parameters: every argument names one, every required one is given, each value fits,
    /// and a sensitive value goes only to a parameter that accepts one.
    ///
    /// - Returns: The names of the arguments whose values are sensitive.
    @discardableResult
    mutating func checkArguments(
        _ arguments: [Identifier: Argument],
        against parameters: [Parameter],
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
        report(.unknownState, file: scope.file, at: pointer, message)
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

    // MARK: Nodes

    mutating func check(_ node: Node, in outer: NodeScope, at pointer: JSONPointer) {
        var scope = outer
        let file = scope.file
        ownNodes[scope.owner, default: 0] += 1
        if let id = node.id, !nodeIDs.insert(id).inserted {
            report(
                .duplicateNodeID,
                file: file,
                at: pointer.appending("id"),
                "Another node in this file has the id \(id). Each node's id is unique in its screen."
            )
        }
        if node.accessibility.isHeader { foundHeader = true }
        if let condition = node.condition {
            check(
                condition,
                fits: .bool,
                isRequired: false,
                in: scope.formulas,
                file: file,
                at: pointer.appending("if")
            )
            scope.formulas = scope.formulas.adding(FormulaTypeChecker.facts(of: condition.syntax))
            if readsRemoteSetting(condition) { scope.isGated = true }
        }
        guard let schema = vocabulary.components[node.type] else {
            return report(
                .unknownComponent,
                file: file,
                at: pointer.appending("type"),
                "No kit and nothing in the app's Swift registers a component named \(node.type)."
            )
        }

        checkModifiers(node.modifiers, in: scope, at: pointer.appending("modifiers"))
        var eventScope = scope
        if case .formula(let disabled)? = node.modifiers.disabled, readsRemoteSetting(disabled) {
            eventScope.isGated = true
        }
        checkAccessibility(node, schema: schema, in: eventScope, at: pointer)

        var slotScopes: [Identifier: NodeScope] = [:]
        switch node.type {
        case .forEach:
            slotScopes["content"] = checkForEach(node, in: scope, at: pointer)
        case .dataPhase:
            slotScopes = checkDataPhase(node, in: scope, at: pointer)
        case .fragment:
            checkFragmentNode(node, in: scope, at: pointer)
        default:
            checkProperties(node, schema: schema, in: scope, at: pointer)
        }

        for name in node.events.keys.sorted() {
            guard let actions = node.events[name] else { continue }
            let eventPointer = pointer.appending("on").appending(name.rawValue)
            guard let event = schema.events.first(where: { $0.name == name }) else {
                let events = schema.events.map(\.name.rawValue).joined(separator: ", ")
                report(
                    .unknownEvent,
                    file: file,
                    at: eventPointer,
                    """
                    \(node.type) has no event \
                    \(name)\(events.isEmpty ? "; it reports none, so put a Button around it" : "; it has: \(events)").
                    """
                )
                continue
            }
            check(actions, isUserAction: event.isUserAction, depth: 1, in: eventScope, at: eventPointer)
        }

        if !node.children.isEmpty && !schema.acceptsChildren {
            report(
                .childrenNotAllowed,
                file: file,
                at: pointer.appending("children"),
                "\(node.type) holds no children. Put them in a slot, or in a stack."
            )
        }
        if node.children.count > limits.children {
            report(
                .outOfRange,
                file: file,
                at: pointer.appending("children"),
                "A node holds at most \(limits.children) children. Use ForEach for long lists."
            )
        }
        for (index, child) in node.children.enumerated() {
            check(child, in: scope, at: pointer.appending("children").appending(index))
        }
        let slotNames = Set(schema.slots.map(\.name))
        for name in node.slots.keys.sorted() where !slotNames.contains(name) {
            report(
                .unknownSlot,
                file: file,
                at: pointer.appending("slots").appending(name.rawValue),
                "\(node.type) has no slot \(name)."
            )
        }
        for slot in schema.slots where slot.isRequired && node.slots[slot.name] == nil {
            report(
                .missingSlot,
                file: file,
                at: pointer.appending("slots"),
                "\(node.type) needs its \(slot.name) slot filled."
            )
        }
        for name in node.slots.keys.sorted() where slotNames.contains(name) {
            if let slot = node.slots[name] {
                check(slot, in: slotScopes[name] ?? scope, at: pointer.appending("slots").appending(name.rawValue))
            }
        }
        if let fallback = node.fallback {
            check(fallback, in: scope, at: pointer.appending("fallback"))
        }
    }

    /// Checks a node's properties against its component's schema.
    private mutating func checkProperties(
        _ node: Node,
        schema: ComponentSchema,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let file = scope.file
        for name in node.properties.keys.sorted() {
            guard let value = node.properties[name] else { continue }
            let propertyPointer = pointer.appending("props").appending(name.rawValue)
            guard let property = schema.property(named: name) else {
                let names = schema.properties.map(\.name.rawValue).joined(separator: ", ")
                report(
                    .unknownProperty,
                    file: file,
                    at: propertyPointer,
                    "\(node.type) has no property \(name). Its properties are: \(names.isEmpty ? "none" : names)."
                )
                continue
            }
            // A node with a fallback draws it when a required property has no value.
            let isRequired = property.isRequired && node.fallback == nil
            checkProperty(value, property, isRequired: isRequired, in: scope, at: propertyPointer)
        }
        let missing = schema.properties.filter { $0.isRequired && node.properties[$0.name] == nil }.map(\.name.rawValue)
        if !missing.isEmpty {
            report(
                .missingProperty,
                file: file,
                at: pointer.appending("props"),
                "\(node.type) needs: \(missing.joined(separator: ", "))."
            )
        }
    }

    private mutating func checkProperty(
        _ value: PropertyValue,
        _ property: ComponentSchema.Property,
        isRequired: Bool,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let file = scope.file
        switch property.input {
        case .constant:
            guard case .literal(let literal) = value else {
                return report(
                    .constantRequired,
                    file: file,
                    at: pointer,
                    "\(property.name) is fixed when the app is checked: give a literal."
                )
            }
            checkLiteral(literal, fits: property.type, file: file, at: pointer)
        case .binding:
            guard case .binding(let path) = value else {
                return report(
                    .bindingRequired,
                    file: file,
                    at: pointer,
                    """
                    \(property.name) reads and writes state: give {\"bind\": \"screen.<key>\"} or {\"bind\": \
                    \"app.<key>\"}.
                    """
                )
            }
            guard let declaration = stateDeclaration(path, in: scope, at: pointer.appending("bind")) else { return }
            if table.checked(declaration.type) != table.checked(property.type) {
                report(
                    .typeMismatch,
                    file: file,
                    at: pointer.appending("bind"),
                    "\(property.name) binds to state of type \(property.type); \(path) is \(declaration.type)."
                )
            }
        case .value:
            if property.type.unwrapped == .text {
                return checkText(value, isRequired: isRequired, in: scope, at: pointer)
            }
            switch value {
            case .literal(let literal):
                checkLiteral(literal, fits: property.type, file: file, at: pointer)
            case .formula(let formula):
                check(formula, fits: property.type, isRequired: isRequired, in: scope.formulas, file: file, at: pointer)
            case .localized, .verbatim:
                report(
                    .typeMismatch,
                    file: file,
                    at: pointer,
                    "Words go only in a property of type text; \(property.name) is \(property.type)."
                )
            case .binding:
                report(
                    .bindingNotWritable,
                    file: file,
                    at: pointer,
                    "\(property.name) only reads its value: give a formula, not a binding."
                )
            }
        }
    }

    /// Checks a `ForEach` and returns the scope its content is checked in, with the element and its index.
    private mutating func checkForEach(_ node: Node, in scope: NodeScope, at pointer: JSONPointer) -> NodeScope {
        let file = scope.file
        let props = pointer.appending("props")
        var content = scope
        checkUnknownProperties(node, allowed: ["items", "key", "as"], at: props, file: file)

        var name: Identifier = "item"
        if let value = node.properties["as"] {
            if case .literal(.string(let text)) = value, let identifier = Identifier(rawValue: text),
               !EvaluationScope.Root.reserved.contains(text) {
                name = identifier
            } else {
                report(
                    .invalidFormat,
                    file: file,
                    at: props.appending("as"),
                    """
                    as is an identifier that isn't one of the fixed roots (app, screen, params, data, settings, env, \
                    result, error, index, it).
                    """
                )
            }
        }

        var element = TypedValue(.any)
        if case .formula(let items)? = node.properties["items"] {
            if let list = check(items, in: scope.formulas, file: file, at: props.appending("items")) {
                switch list.type {
                case .list(let type): element = TypedValue(type, isSensitive: list.isSensitive)
                case .any: element = TypedValue(.any, isSensitive: list.isSensitive)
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
        content.formulas = scope.formulas
            .binding(name.rawValue, to: element)
            .binding(EvaluationScope.Root.index.name, to: TypedValue(.integer))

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

    /// Checks a `DataPhase` and returns the scopes of its slots: `loaded` and `empty` know the value is there, and
    /// `failed` knows the error is.
    private mutating func checkDataPhase(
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
                    : "The screen has no data named \(text)."
            )
            return [:]
        }
        var loaded = scope
        loaded.formulas = scope.formulas.adding(["data.\(name).value"])
        var failed = scope
        failed.formulas = scope.formulas.adding(["data.\(name).error"])
        return ["loaded": loaded, "empty": loaded, "failed": failed]
    }

    /// Checks a `Fragment` node: the fragment it names, and its other properties as the fragment's parameters.
    private mutating func checkFragmentNode(_ node: Node, in scope: NodeScope, at pointer: JSONPointer) {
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
                "No fragment in fragments/ is named \(text)."
            )
        }
        inserts[scope.owner, default: [:]][id, default: 0] += 1
        if scope.isGated, !cyclicFragments.contains(id), containsFeature(fragment.value.body, seen: []) {
            report(
                .remoteSettingGatesFeature,
                file: file,
                at: pointer.appending("if"),
                """
                A remotely changed setting can't decide whether a person can navigate, open a link or use a \
                capability. Show it always, or decide in a new app version.
                """
            )
        }
        var arguments: [Identifier: Argument] = [:]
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
        let parameters = fragment.value.parameters.map { Parameter($0.key, $0.value, isSensitive: true) }
        let sensitive = checkArguments(
            arguments,
            against: parameters,
            in: scope.formulas,
            file: file,
            at: props,
            sink: nil
        )
        for name in sensitive {
            discoveredSensitive.insert(ParameterKey(owner: .fragment(id), name: name))
        }
    }

    private mutating func checkUnknownProperties(
        _ node: Node,
        allowed: Set<Identifier>,
        at pointer: JSONPointer,
        file: String
    ) {
        for name in node.properties.keys.sorted() where !allowed.contains(name) {
            report(
                .unknownProperty,
                file: file,
                at: pointer.appending(name.rawValue),
                """
                \(node.type) has no property \(name). Its properties are: \
                \(allowed.map(\.rawValue).sorted().joined(separator: ", ")).
                """
            )
        }
    }

    // MARK: Modifiers and accessibility

    private mutating func checkModifiers(_ modifiers: Node.Modifiers, in scope: NodeScope, at pointer: JSONPointer) {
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

    private mutating func checkAccessibility(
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
