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

    /// Notes a part that doesn't hold, which fails the file.
    mutating func reject(_ diagnostic: Diagnostic) {
        diagnostics.append(diagnostic)
    }
}

// MARK: Files

extension DefinitionDecoder {
    mutating func app(_ root: Object) -> AppManifest? {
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

    mutating func screen(_ root: Object) -> ScreenDefinition? {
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

    mutating func fragment(_ root: Object) -> FragmentDefinition? {
        FragmentDefinition(
            version: root.version,
            id: root.identifier("id"),
            parameters: parameters(root.optionalObject("params")),
            body: node(root.member("body"))
        )
    }

    mutating func theme(_ root: Object) -> ThemeDefinition? {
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

    mutating func data(_ root: Object) -> DataDefinition? {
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

    mutating func settings(_ root: Object) -> SettingsDefinition? {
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

    mutating func lock(_ root: Object) -> LockFile? {
        LockFile(
            version: root.version,
            renderer: root.string("renderer"),
            files: Dictionary(uniqueKeysWithValues: root.object("files").sortedMembers.map { ($0.0, $0.1.stringValue) })
        )
    }
}
