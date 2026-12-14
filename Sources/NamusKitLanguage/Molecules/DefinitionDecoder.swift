import Foundation
import NamusKitIdentity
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

    /// The value `read` makes of `member`'s text, which the shape check has already held to the grammar.
    ///
    /// Should the grammar and this decoder ever disagree, the file is refused here rather than given a value it
    /// didn't say: `placeholder` only stands in until ``decode(_:kind:)`` returns nil for the refused file.
    mutating func parse<Value>(
        _ member: Object,
        _ what: String,
        placeholder: Value,
        _ read: (String) -> Value?
    ) -> Value {
        if let value = read(member.stringValue) { return value }
        reject(Diagnostic(
            .invalidFormat, file: file, at: member.pointer,
            "The grammar allows this \(what), and the reader can't build one from it. The file is refused."
        ))
        return placeholder
    }

    /// The value `read` makes of an optional member's text, or `absent` when the member isn't there.
    mutating func parse<Value>(_ member: Object?, _ what: String, absent: Value, _ read: (String) -> Value?) -> Value {
        guard let member else { return absent }
        return parse(member, what, placeholder: absent, read)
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
            minimumRenderer: parse(
                root.member("minimumRenderer"), "version", placeholder: .current, FormatVersion.init
            ),
            strings: AppManifest.Strings(table: strings.string("table"), locales: strings.member("locales").strings),
            themes: AppManifest.Themes(
                defaultTheme: theme.identifier("default"),
                choices: theme.optional("choices")?.strings.compactMap(Identifier.init(rawValue:)) ?? []
            ),
            navigation: navigationValue,
            state: stateDeclarations(root.optionalObject("state")),
            capabilities: root.optional("capabilities")?.strings.compactMap(QualifiedName.init(rawValue:)) ?? [],
            backends: root.optionalObject("backends")?.identifierMap { backend in
                let budget = backend.optionalObject("writeBudget")
                return AppManifest.Backend(
                    baseURL: parse(
                        backend.member("baseURL"), "URL", placeholder: URL.homeDirectory
                    ) { URL(string: $0) },
                    credential: backend.optionalIdentifier("credential"),
                    route: parse(
                        backend.member("route"), "route", placeholder: .direct, AppManifest.Route.init(rawValue:)
                    ),
                    writeBudget: budget.map {
                        AppManifest.Backend.WriteBudget(
                            burst: $0.integer("burst"), refillPerSecond: $0.number("refillPerSecond")
                        )
                    },
                    allowsSensitive: backend.bool("allowsSensitive")
                )
            } ?? [:],
            imageHosts: images?.optional("hosts")?.strings ?? [],
            links: root.optionalObject("links")?.identifierMap { link in
                AppManifest.Link(
                    template: link.string("url"),
                    parameters: link.optionalObject("params")?.identifierMap { kind in
                        parse(
                            kind, "parameter kind", placeholder: .string, AppManifest.Link.ParameterKind.init(rawValue:)
                        )
                    } ?? [:],
                    destination: parse(
                        link.optional("opens"),
                        "destination",
                        absent: .inApp,
                        AppManifest.Link.Destination.init(rawValue:)
                    )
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
            title: root.optional("title").map { propertyValue($0) },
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
                    title: propertyValue(alert.member("title")),
                    message: alert.optional("message").map { propertyValue($0) },
                    style: parse(
                        alert.optional("style"),
                        "alert style",
                        absent: .alert,
                        ScreenDefinition.Alert.Style.init(rawValue:)
                    ),
                    options: alert.array("buttons").map { button in
                        ScreenDefinition.Alert.Option(
                            title: localizedText(button.member("title")),
                            role: button.optionalString("role").flatMap(ScreenDefinition.Alert.Role.init(rawValue:)),
                            actions: button.optional("do").map { actions($0) } ?? []
                        )
                    }
                )
            } ?? [:],
            toolbar: root.optional("toolbar")?.elements.map { item in
                ScreenDefinition.ToolbarEntry(
                    placement: parse(
                        item.member("placement"), "placement", placeholder: .primaryAction,
                        ScreenDefinition.ToolbarPlacement.init
                    ),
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
            family: parse(
                root.member("family"), "theme family", placeholder: .glass, ThemeDefinition.Family.init(rawValue:)
            ),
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
                // A field is its type, or an object with its type and whether it holds personal data.
                let fields = declaration.sortedMembers.compactMap { field, member -> RecordType.Field? in
                    let isDetailed = member.optional("type") != nil
                    let type = isDetailed ? member.member("type") : member
                    guard let name = Identifier(rawValue: field), let valueType = valueType(type) else { return nil }
                    let isSensitive = isDetailed && member.bool("sensitive")
                    return RecordType.Field(name, valueType, isSensitive: isSensitive)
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
                    method: parse(
                        endpoint.member("method"), "method", placeholder: .get, DataDefinition.Method.init(rawValue:)
                    ),
                    path: endpoint.member("path").elementValues.map { part($0) },
                    parameters: parameters(endpoint.optionalObject("params")),
                    query: Dictionary(
                        uniqueKeysWithValues: (endpoint.optionalObject("query")?.sortedMembers ?? []).map {
                            ($0.0, part($0.1))
                        }
                    ),
                    body: endpoint.optionalObject("body")?.identifierMap { $0.identifier("param") } ?? [:],
                    response: valueType(endpoint.member("response")) ?? .string,
                    // A response is sensitive unless its endpoint says it isn't, and then when the request sent a
                    // sensitive value: an endpoint that doesn't say is treated as returning personal data.
                    responseSensitivity: endpoint.optionalBool("sensitive") == false ? .followsArguments : .always,
                    maximumResponseBytes: endpoint.optionalInteger("maxResponseBytes"),
                    isIdempotent: endpoint.optionalBool("isIdempotent"),
                    timeout: endpoint.optionalString("timeout").flatMap(DurationText.duration(from:))
                )
            } ?? [:],
            sources: root.optionalObject("sources")?.identifierMap { source in
                let origin: DataDefinition.Origin
                // A source that reads an endpoint which says its response is sensitive is sensitive.
                var readsSensitiveEndpoint = false
                if let endpoint = source.optionalIdentifier("endpoint") {
                    origin = .endpoint(endpoint)
                    readsSensitiveEndpoint = root.optionalObject("endpoints")?.optionalObject(endpoint.rawValue)?
                        .optionalBool("sensitive") == true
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
                    isSensitive: source.bool("sensitive") || readsSensitiveEndpoint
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
                    kind: parse(
                        setting.member("type"),
                        "setting type",
                        placeholder: .string,
                        SettingsDefinition.Kind.init(rawValue:)
                    ),
                    defaultValue: literal(setting.member("default")),
                    range: range(setting.optional("range")),
                    choices: setting.optional("choices")?.strings.compactMap(Identifier.init(rawValue:)) ?? [],
                    maximumLength: setting.optionalInteger("maxLength"),
                    isRemote: setting.bool("remote")
                )
            },
            remote: remote.flatMap { remote in
                let keyText = remote.member("signedBy")
                guard let key = try? VerifyingKey(base64URLEncoded: keyText.stringValue) else {
                    reject(Diagnostic(
                        .invalidFormat, file: file, at: keyText.pointer,
                        """
                        The key isn't an Ed25519 public key: a valid point, not of small order, in 43 characters \
                        of base64url.
                        """
                    ))
                    return nil
                }
                return SettingsDefinition.Remote(
                    endpoint: remote.qualifiedName("endpoint"),
                    signedBy: key,
                    refresh: parse(remote.member("refresh"), "duration", placeholder: .zero, DurationText.duration)
                )
            }
        )
    }

    mutating func lock(_ root: Object) -> Lockfile.Contents? {
        Lockfile.Contents(
            version: root.version,
            files: Dictionary(uniqueKeysWithValues: root.object("files").sortedMembers.map { ($0.0, $0.1.stringValue) })
        )
    }
}
