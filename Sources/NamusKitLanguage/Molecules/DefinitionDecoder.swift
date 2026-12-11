import Foundation
import NamusKitWire

/// Builds the typed definition from a file that already fits its shape, rebuilding every value from the fields its
/// type lists, and parsing the formulas and types inside it.
///
/// The shape check has run first, so the JSON kinds here are known; what can still fail is a formula or a type that
/// follows its string rule but not its grammar, and each such failure becomes a diagnostic at its pointer.
struct DefinitionDecoder {
    let file: String
    let limits: Limits
    private(set) var diagnostics: [Diagnostic] = []

    init(file: String, limits: Limits) {
        self.file = file
        self.limits = limits
    }

    /// The definition of `kind` in `value`; nil when a part of it failed, with the diagnostics saying why.
    mutating func decode(_ value: JSONValue, kind: String) -> Definition? {
        let root = Object(value, at: .root)
        let definition: Definition? = switch kind {
        case "app": app(root).map { Definition.app($0) }
        case "screen": screen(root).map(Definition.screen)
        case "fragment": fragment(root).map(Definition.fragment)
        case "theme": theme(root).map(Definition.theme)
        case "data": data(root).map(Definition.data)
        case "settings": settings(root).map(Definition.settings)
        case "lock": lock(root).map(Definition.lock)
        default: nil
        }
        return diagnostics.isEmpty ? definition : nil
    }

    // MARK: Files

    private mutating func app(_ root: Object) -> AppManifest? {
        let strings = root.object("strings")
        let theme = root.object("theme")
        let navigation = root.object("navigation")
        let images = root.optionalObject("images")
        let navigationValue: AppManifest.Navigation
        if let stack = navigation.optionalObject("stack") {
            navigationValue = .stack(root: stack.identifier("root"))
        } else {
            navigationValue = .tabs(navigation.array("tabs").map { tab in
                AppManifest.Tab(
                    id: tab.identifier("id"),
                    title: localizedText(tab.member("title")),
                    systemImage: tab.string("systemImage"),
                    root: tab.identifier("root"),
                    badge: tab.optional("badge").flatMap { formula($0) },
                    isSearch: tab.optionalString("role") == "search"
                )
            })
        }
        return AppManifest(
            version: root.version,
            id: root.identifier("id"),
            minimumRenderer: FormatVersion(root.string("minimumRenderer")) ?? .current,
            strings: AppManifest.Strings(table: strings.string("table"), locales: strings.member("locales").strings),
            themes: AppManifest.Themes(
                defaultTheme: theme.identifier("default"),
                choices: theme.optional("choices")?.strings.compactMap(Identifier.init(rawValue:)) ?? []
            ),
            navigation: navigationValue,
            state: stateDeclarations(root.optionalObject("state")),
            capabilities: root.optional("capabilities")?.strings.compactMap(QualifiedName.init(rawValue:)) ?? [],
            backends: root.optionalObject("backends")?.identifierMap { backend in
                let writes = backend.optionalObject("writes")
                return AppManifest.Backend(
                    baseURL: URL(string: backend.string("baseURL")) ?? URL(filePath: "/"),
                    credential: backend.optionalIdentifier("credential"),
                    route: AppManifest.Route(rawValue: backend.string("route")) ?? .direct,
                    writes: writes.map {
                        AppManifest.Backend.Writes(burst: $0.integer("burst"), perSecond: $0.number("perSecond"))
                    },
                    allowsSensitive: backend.bool("allowsSensitive")
                )
            } ?? [:],
            imageHosts: images?.optional("hosts")?.strings ?? [],
            links: root.optionalObject("links")?.identifierMap { link in
                AppManifest.Link(
                    template: link.string("url"),
                    parameters: link.optionalObject("params")?.identifierMap { kind in
                        AppManifest.Link.ParameterKind(rawValue: kind.stringValue) ?? .string
                    } ?? [:],
                    destination: link.optionalString("opens").flatMap(AppManifest.Link.Destination.init(rawValue:))
                        ?? .inApp
                )
            } ?? [:],
            deepLinks: root.optional("deepLinks")?.elements.map { link in
                AppManifest.DeepLink(
                    pattern: link.string("pattern"),
                    screen: link.identifier("screen"),
                    confirmation: link.optional("confirm").map { localizedText($0) }
                )
            } ?? [],
            settings: root.optionalIdentifier("settings")
        )
    }

    private mutating func screen(_ root: Object) -> ScreenDefinition? {
        let events = root.optionalObject("on")
        var eventLists: [ScreenDefinition.Event: [Action]] = [:]
        for event in ScreenDefinition.Event.allCases {
            if let list = events?.optional(event.rawValue) { eventLists[event] = actions(list) }
        }
        return ScreenDefinition(
            version: root.version,
            id: root.identifier("id"),
            title: root.optional("title").flatMap { propertyValue($0) },
            titleDisplay: root.optionalString("titleDisplay").flatMap(ScreenDefinition.TitleDisplay.init(rawValue:)),
            parameters: parameters(root.optionalObject("params")),
            state: stateDeclarations(root.optionalObject("state")),
            data: root.optionalObject("data")?.identifierMap { request in
                ScreenDefinition.DataRequest(
                    source: request.qualifiedName("source"),
                    arguments: arguments(request.optionalObject("with"))
                )
            } ?? [:],
            actionLists: root.optionalObject("actions")?.identifierMap { actions($0) } ?? [:],
            alerts: root.optionalObject("alerts")?.identifierMap { alert in
                ScreenDefinition.Alert(
                    title: propertyValue(alert.member("title")) ?? .verbatim(""),
                    message: alert.optional("message").flatMap { propertyValue($0) },
                    style: alert.optionalString("style").flatMap(ScreenDefinition.Alert.Style.init(rawValue:))
                        ?? .alert,
                    buttons: alert.array("buttons").map { button in
                        ScreenDefinition.Alert.Button(
                            title: localizedText(button.member("title")),
                            role: button.optionalString("role").flatMap(ScreenDefinition.Alert.Role.init(rawValue:)),
                            actions: button.optional("do").map { actions($0) } ?? []
                        )
                    }
                )
            } ?? [:],
            toolbar: root.optional("toolbar")?.elements.map { item in
                ScreenDefinition.ToolbarItem(
                    placement: ScreenDefinition.ToolbarPlacement(rawValue: item.string("placement")) ?? .primaryAction,
                    item: node(item.member("item"))
                )
            } ?? [],
            search: root.optionalObject("search").map { search in
                ScreenDefinition.Search(
                    text: StatePath(search.object("text").string("bind")) ?? StatePath(scope: .screen, key: "search"),
                    prompt: localizedText(search.member("prompt"))
                )
            },
            events: eventLists,
            body: node(root.member("body")),
            bottomBar: root.optional("bottomBar").map { node($0) },
            componentTokens: tokens(root.optionalObject("componentTokens"))
        )
    }

    private mutating func fragment(_ root: Object) -> FragmentDefinition? {
        FragmentDefinition(
            version: root.version,
            id: root.identifier("id"),
            parameters: parameters(root.optionalObject("params")),
            body: node(root.member("body"))
        )
    }

    private mutating func theme(_ root: Object) -> ThemeDefinition? {
        let brand = root.object("brand")
        return ThemeDefinition(
            version: root.version,
            id: root.identifier("id"),
            family: ThemeDefinition.Family(rawValue: root.string("family")) ?? .glass,
            brand: ThemeDefinition.Brand(
                accent: brand.string("accent"),
                success: brand.optionalString("success"),
                warning: brand.optionalString("warning"),
                danger: brand.optionalString("danger"),
                tintsSurfaces: brand.bool("tintsSurfaces"),
                typeDesign: brand.optionalObject("typography")?.optionalString("design")
                    .flatMap(ThemeDefinition.TypeDesign.init(rawValue:))
            ),
            componentTokens: tokens(root.optionalObject("components"))
        )
    }

    private mutating func data(_ root: Object) -> DataDefinition? {
        var records: [RecordType] = []
        var enumerations: [EnumerationType] = []
        for (name, declaration) in root.optionalObject("types")?.sortedMembers ?? [] {
            if let cases = declaration.optional("enum") {
                enumerations.append(EnumerationType(name, cases: cases.strings.compactMap(Identifier.init(rawValue:))))
            } else {
                let fields = declaration.sortedMembers.compactMap { field, type -> RecordType.Field? in
                    guard let name = Identifier(rawValue: field), let valueType = valueType(type) else { return nil }
                    return RecordType.Field(name, valueType)
                }
                records.append(RecordType(name, fields: fields))
            }
        }
        return DataDefinition(
            version: root.version,
            id: root.identifier("id"),
            records: records,
            enumerations: enumerations,
            endpoints: root.optionalObject("endpoints")?.identifierMap { endpoint in
                DataDefinition.Endpoint(
                    backend: endpoint.identifier("backend"),
                    method: DataDefinition.Method(rawValue: endpoint.string("method")) ?? .get,
                    path: endpoint.member("path").elementValues.map { part($0) },
                    parameters: parameters(endpoint.optionalObject("params")),
                    query: Dictionary(
                        uniqueKeysWithValues: (endpoint.optionalObject("query")?.sortedMembers ?? []).map {
                            ($0.0, part($0.1))
                        }
                    ),
                    body: endpoint.optionalObject("body")?.identifierMap { $0.identifier("param") } ?? [:],
                    response: valueType(endpoint.member("response")) ?? .string,
                    maximumResponseBytes: endpoint.optionalInteger("maxResponseBytes"),
                    isIdempotent: endpoint.optionalBool("isIdempotent"),
                    timeout: endpoint.optionalString("timeout").flatMap(DurationText.duration(from:))
                )
            } ?? [:],
            sources: root.optionalObject("sources")?.identifierMap { source in
                let origin: DataDefinition.Origin
                if let endpoint = source.optionalIdentifier("endpoint") {
                    origin = .endpoint(endpoint)
                } else if let provider = source.optionalString("provider").flatMap(QualifiedName.init(rawValue:)) {
                    origin = .provider(provider)
                } else if let socket = source.optionalObject("socket") {
                    origin = .socket(DataDefinition.Socket(
                        backend: socket.identifier("backend"),
                        path: socket.member("path").strings,
                        message: valueType(socket.member("message")) ?? .string
                    ))
                } else {
                    origin = .bundled(
                        file: source.string("static"),
                        type: source.optional("staticType").flatMap { valueType($0) } ?? .string
                    )
                }
                let cache = source.optionalObject("cache")
                return DataDefinition.Source(
                    origin: origin,
                    cache: cache.map { cache in
                        DataDefinition.Cache(
                            maximumAge: cache.optionalString("maxAge").flatMap(DurationText.duration(from:)),
                            storage: cache.optionalString("storage").flatMap(DataDefinition.Storage.init(rawValue:))
                        )
                    },
                    pageSize: source.optionalInteger("pageSize"),
                    isSensitive: source.bool("sensitive")
                )
            } ?? [:]
        )
    }

    private mutating func settings(_ root: Object) -> SettingsDefinition? {
        let remote = root.optionalObject("remote")
        return SettingsDefinition(
            version: root.version,
            id: root.identifier("id"),
            values: root.object("values").identifierMap { setting in
                SettingsDefinition.Setting(
                    kind: SettingsDefinition.Kind(rawValue: setting.string("type")) ?? .string,
                    defaultValue: literal(setting.member("default")),
                    range: range(setting.optional("range")),
                    choices: setting.optional("choices")?.strings.compactMap(Identifier.init(rawValue:)) ?? [],
                    maximumLength: setting.optionalInteger("maxLength"),
                    isRemote: setting.bool("remote")
                )
            },
            remote: remote.map { remote in
                SettingsDefinition.Remote(
                    endpoint: remote.qualifiedName("endpoint"),
                    signedBy: remote.string("signedBy"),
                    refresh: DurationText.duration(from: remote.string("refresh")) ?? .seconds(3_600)
                )
            }
        )
    }

    private mutating func lock(_ root: Object) -> LockFile? {
        LockFile(
            version: root.version,
            renderer: root.string("renderer"),
            files: Dictionary(uniqueKeysWithValues: root.object("files").sortedMembers.map { ($0.0, $0.1.stringValue) })
        )
    }

    // MARK: Parts

    mutating func node(_ value: Object) -> Node {
        let modifiers = value.optionalObject("modifiers")
        let accessibility = value.optionalObject("a11y")
        return Node(
            type: ComponentType(rawValue: value.string("type")) ?? .fragment,
            id: value.optionalIdentifier("id"),
            condition: value.optional("if").flatMap { formula($0) },
            properties: value.optionalObject("props")?.identifierMap { propertyValue($0) }.compactMapValues { $0 }
                ?? [:],
            modifiers: modifiers.map { self.modifiers($0) } ?? Node.Modifiers(),
            accessibility: accessibility.map { self.accessibility($0) } ?? Node.Accessibility(),
            events: value.optionalObject("on")?.identifierMap { actions($0) } ?? [:],
            children: value.optional("children")?.elements.map { node($0) } ?? [],
            slots: value.optionalObject("slots")?.identifierMap { node($0) } ?? [:],
            fallback: value.optional("fallback").map { node($0) }
        )
    }

    private mutating func modifiers(_ value: Object) -> Node.Modifiers {
        var modifiers = Node.Modifiers()
        if let padding = value.optional("padding") {
            if case .string(let name) = padding.json, let spacing = Node.Modifiers.Spacing(rawValue: name) {
                modifiers.padding = .all(spacing)
            } else {
                let edges = Set(padding.member("edges").strings.compactMap(Node.Modifiers.Edge.init(rawValue:)))
                let amount = Node.Modifiers.Spacing(rawValue: padding.string("amount")) ?? .medium
                modifiers.padding = .edges(edges, amount)
            }
        }
        modifiers.surface = value.optional("surface").flatMap { propertyValue($0) }
        if let frame = value.optionalObject("frame") {
            modifiers.frame = Node.Modifiers.Frame(
                width: frame.optionalString("width").flatMap(Node.Modifiers.Sizing.init(rawValue:)),
                height: frame.optionalString("height").flatMap(Node.Modifiers.Sizing.init(rawValue:)),
                alignment: frame.optionalString("alignment").flatMap(Node.Modifiers.Alignment.init(rawValue:))
            )
        }
        modifiers.disabled = value.optional("disabled").flatMap { propertyValue($0) }
        modifiers.concealed = value.optional("concealed").flatMap { propertyValue($0) }
        modifiers.skeleton = value.optional("skeleton").flatMap { propertyValue($0) }
        modifiers.privacySensitive = value.optionalBool("privacySensitive")
        modifiers.legibilityScrim = value.optionalString("legibilityScrim").flatMap(
            Node.Modifiers.ScrimEdge.init(rawValue:)
        )
        modifiers.componentTokens = tokens(value.optionalObject("componentTokens"))
        return modifiers
    }

    private mutating func accessibility(_ value: Object) -> Node.Accessibility {
        var accessibility = Node.Accessibility()
        accessibility.label = value.optional("label").flatMap { propertyValue($0) }
        accessibility.hint = value.optional("hint").flatMap { propertyValue($0) }
        accessibility.value = value.optional("value").flatMap { propertyValue($0) }
        accessibility.isHidden = value.bool("hidden")
        accessibility.isHeader = value.bool("isHeader")
        accessibility.combinesChildren = value.bool("combine")
        accessibility.sortPriority = value.optionalInteger("sortPriority")
        accessibility.actions = value.optional("actions")?.elements.map { action in
            Node.Accessibility.CustomAction(
                name: propertyValue(action.member("name")) ?? .verbatim(""),
                actions: actions(action.member("do"))
            )
        } ?? []
        return accessibility
    }

    mutating func actions(_ value: Object) -> [Action] {
        value.elements.compactMap { action($0) }
    }

    private mutating func action(_ value: Object) -> Action? {
        let name = value.string("do")
        let with = arguments(value.optionalObject("with"))
        let effect: Action.Effect
        switch name {
        case "state.set":
            guard let path = StatePath(value.string("path")), let argument = argument(value.member("value")) else {
                return nil
            }
            effect = .setState(path, argument)
        case "state.reset":
            guard let path = StatePath(value.string("path")) else { return nil }
            effect = .resetState(path)
        case "navigate.push": effect = .push(screen: value.identifier("screen"), arguments: with)
        case "navigate.present":
            effect = .present(
                screen: value.identifier("screen"),
                arguments: with,
                style: value.optionalString("style").flatMap(Action.PresentationStyle.init(rawValue:)) ?? .sheet
            )
        case "navigate.back": effect = .back
        case "navigate.dismiss": effect = .dismiss
        case "navigate.tab": effect = .selectTab(value.identifier("tab"))
        case "alert.show": effect = .showAlert(value.identifier("alert"))
        case "data.reload": effect = .reload(source: value.identifier("source"))
        case "data.loadMore": effect = .loadMore(source: value.identifier("source"))
        case "theme.choose": effect = .chooseTheme(value.identifier("theme"))
        case "run": effect = .run(value.identifier("actions"))
        case "api.send": effect = .send(endpoint: value.qualifiedName("endpoint"), arguments: with)
        case "link.open": effect = .openLink(value.identifier("link"), arguments: with)
        case "share.show":
            if let text = value.optional("text") {
                guard let content = propertyValue(text) else { return nil }
                effect = .share(.text(content))
            } else {
                effect = .share(.link(value.identifier("link"), arguments: with))
            }
        case "permission.request":
            effect = .requestPermission(SystemPermission(rawValue: value.string("permission")) ?? .notifications)
        default:
            guard let capability = QualifiedName(rawValue: name) else { return nil }
            effect = .capability(capability, arguments: with)
        }
        return Action(
            effect: effect,
            condition: value.optional("if").flatMap { formula($0) },
            onSuccess: value.optional("then").map { actions($0) } ?? [],
            onFailure: value.optional("catch").map { actions($0) } ?? [],
            onCompletion: value.optional("finally").map { actions($0) } ?? []
        )
    }

    private mutating func stateDeclarations(_ value: Object?) -> [Identifier: StateDeclaration] {
        value?.identifierMap { declaration in
            StateDeclaration(
                type: valueType(declaration.member("type")) ?? .string,
                initial: literal(declaration.member("initial")),
                range: range(declaration.optional("range")),
                maximumLength: declaration.optionalInteger("maxLength"),
                isPersisted: declaration.bool("persist"),
                isSensitive: declaration.bool("sensitive")
            )
        } ?? [:]
    }

    private mutating func parameters(_ value: Object?) -> [Identifier: ValueType] {
        value?.identifierMap { valueType($0) }.compactMapValues { $0 } ?? [:]
    }

    private mutating func arguments(_ value: Object?) -> [Identifier: Argument] {
        value?.identifierMap { argument($0) }.compactMapValues { $0 } ?? [:]
    }

    private func tokens(_ value: Object?) -> [Identifier: [Identifier: Literal]] {
        var tokens: [Identifier: [Identifier: Literal]] = [:]
        for (component, values) in value?.sortedMembers ?? [] {
            guard let component = Identifier(rawValue: component) else { continue }
            var entries: [Identifier: Literal] = [:]
            for (token, literal) in values.sortedMembers {
                if let token = Identifier(rawValue: token) { entries[token] = self.literal(literal) }
            }
            tokens[component] = entries
        }
        return tokens
    }

    private mutating func range(_ value: Object?) -> ClosedRange<Double>? {
        guard let value else { return nil }
        let bounds = value.elements.map(\.numberValue)
        guard bounds.count == 2, bounds[0] <= bounds[1] else {
            diagnostics.append(Diagnostic(
                .outOfRange, file: file, at: value.pointer,
                "A range is [lowest, highest], with the lowest first."
            ))
            return nil
        }
        return bounds[0]...bounds[1]
    }

    private func part(_ value: Object) -> DataDefinition.Part {
        if case .string(let text) = value.json { return .fixed(text) }
        return .parameter(value.identifier("param"))
    }

    // MARK: Values

    func literal(_ value: Object) -> Literal {
        Self.literal(value.json)
    }

    static func literal(_ value: JSONValue) -> Literal {
        switch value {
        case .null, .object: .null
        case .bool(let flag): .bool(flag)
        case .number(let number): .number(number)
        case .string(let text): .string(text)
        case .array(let elements): .list(elements.map(literal))
        }
    }

    mutating func formula(_ value: Object) -> Formula? {
        let source = value.string("=")
        var parser = FormulaParser(limits: limits)
        do {
            return Formula(source: source, syntax: try parser.parse(source))
        } catch {
            diagnostics.append(error.diagnostic(file: file, at: value.pointer.appending("=")))
            return nil
        }
    }

    mutating func argument(_ value: Object) -> Argument? {
        if case .object = value.json { return formula(value).map(Argument.formula) }
        return .literal(literal(value))
    }

    mutating func localizedText(_ value: Object) -> LocalizedText {
        LocalizedText(
            key: StringKey(rawValue: value.string("string")) ?? "invalid",
            arguments: value.optional("args")?.elements.compactMap { argument($0) } ?? []
        )
    }

    mutating func propertyValue(_ value: Object) -> PropertyValue? {
        guard case .object(let members) = value.json else { return .literal(literal(value)) }
        if members["="] != nil { return formula(value).map(PropertyValue.formula) }
        if members["string"] != nil { return .localized(localizedText(value)) }
        if let text = members["verbatim"], case .string(let words) = text { return .verbatim(words) }
        if case .string(let path)? = members["bind"], let statePath = StatePath(path) { return .binding(statePath) }
        return nil
    }

    mutating func valueType(_ value: Object) -> ValueType? {
        guard let type = ValueType(parsing: value.stringValue) else {
            diagnostics.append(Diagnostic(
                .invalidType, file: file, at: value.pointer,
                "Expected a type: a built-in name or an upper camel case name, such as list<Product>?."
            ))
            return nil
        }
        return type
    }
}

/// A JSON value and where it is, with readers that assume the shape check has run.
struct Object {
    let json: JSONValue
    let pointer: JSONPointer

    init(_ json: JSONValue, at pointer: JSONPointer) {
        self.json = json
        self.pointer = pointer
    }

    private var members: [String: JSONValue] {
        if case .object(let members) = json { return members }
        return [:]
    }

    var sortedMembers: [(String, Object)] {
        members.sorted { $0.key < $1.key }.map { ($0.key, Object($0.value, at: pointer.appending($0.key))) }
    }

    var elements: [Object] {
        guard case .array(let elements) = json else { return [] }
        return elements.enumerated().map { Object($0.element, at: pointer.appending($0.offset)) }
    }

    var elementValues: [Object] { elements }

    var strings: [String] { elements.map(\.stringValue) }

    var stringValue: String {
        if case .string(let text) = json { return text }
        return ""
    }

    var numberValue: Double {
        if case .number(let number) = json { return number }
        return 0
    }

    var version: FormatVersion { FormatVersion(string("namus")) ?? .current }

    func member(_ name: String) -> Object { Object(members[name] ?? .null, at: pointer.appending(name)) }
    func optional(_ name: String) -> Object? { members[name].map { Object($0, at: pointer.appending(name)) } }
    func object(_ name: String) -> Object { member(name) }
    func optionalObject(_ name: String) -> Object? { optional(name) }
    func array(_ name: String) -> [Object] { member(name).elements }
    func string(_ name: String) -> String { member(name).stringValue }
    func optionalString(_ name: String) -> String? { optional(name)?.stringValue }
    func bool(_ name: String) -> Bool { optionalBool(name) ?? false }

    func optionalBool(_ name: String) -> Bool? {
        if case .bool(let flag)? = members[name] { return flag }
        return nil
    }

    func number(_ name: String) -> Double { member(name).numberValue }
    func integer(_ name: String) -> Int { optionalInteger(name) ?? 0 }

    func optionalInteger(_ name: String) -> Int? {
        guard case .number(let number)? = members[name], let integer = Int(exactly: number) else { return nil }
        return integer
    }

    func identifier(_ name: String) -> Identifier { Identifier(rawValue: string(name)) ?? "invalid" }
    func optionalIdentifier(_ name: String) -> Identifier? { optionalString(name).flatMap(Identifier.init(rawValue:)) }
    func qualifiedName(_ name: String) -> QualifiedName { QualifiedName(rawValue: string(name)) ?? "invalid" }

    /// The members keyed by identifier, each transformed.
    func identifierMap<Element>(_ transform: (Object) -> Element) -> [Identifier: Element] {
        var result: [Identifier: Element] = [:]
        for (key, value) in sortedMembers {
            if let identifier = Identifier(rawValue: key) { result[identifier] = transform(value) }
        }
        return result
    }
}
