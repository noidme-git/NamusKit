/// A project that passed every check: the only form of a project a renderer accepts.
///
/// There's no public initialiser. ``AppLoader`` makes one, after checking the bundle's files against the lock,
/// reading each strictly and validating the whole app against the ``Vocabulary``; so in Swift's type system there's
/// no way to render definitions that weren't validated. Every reference in it resolves, every formula and binding
/// type-checks, every capability is declared and registered, and every sensitive value flows only where it may.
public struct ValidatedApp: Sendable {
    /// The app manifest.
    public let manifest: AppManifest
    /// The screens, by identifier.
    public let screens: [Identifier: ScreenDefinition]
    /// The fragments, by identifier.
    public let fragments: [Identifier: FragmentDefinition]
    /// The themes, by identifier.
    public let themes: [Identifier: ThemeDefinition]
    /// The data files, by identifier.
    public let dataFiles: [Identifier: DataDefinition]
    /// The settings; nil when the app has none.
    public let settings: SettingsDefinition?
    /// What kits and the app registered, which the app was validated against.
    public let vocabulary: Vocabulary
    /// The problems that don't stop the app running, such as a declared capability nothing uses.
    public let warnings: [Diagnostic]
    /// How many nodes the app's screens hold, with fragments inserted.
    public let nodeCount: Int
    /// The records content may hold, from data files and registrations, by name.
    public let records: [String: RecordType]
    /// The enumerations content may hold, by name.
    public let enumerations: [String: EnumerationType]
    /// The limits the app was validated with, which its content, state and settings are read with too.
    public let limits: Limits
    /// The bundled content of static sources, as read and checked, by its file name in `data/`.
    let bundledContent: [String: Value]
    /// The data of each screen whose value is sensitive as a whole, by the screen's identifier.
    let sensitiveData: [Identifier: Set<Identifier>]

    init(
        manifest: AppManifest,
        screens: [Identifier: ScreenDefinition],
        fragments: [Identifier: FragmentDefinition],
        themes: [Identifier: ThemeDefinition],
        dataFiles: [Identifier: DataDefinition],
        settings: SettingsDefinition?,
        vocabulary: Vocabulary,
        warnings: [Diagnostic],
        nodeCount: Int,
        records: [String: RecordType],
        enumerations: [String: EnumerationType],
        limits: Limits,
        bundledContent: [String: Value],
        sensitiveData: [Identifier: Set<Identifier>]
    ) {
        self.manifest = manifest
        self.screens = screens
        self.fragments = fragments
        self.themes = themes
        self.dataFiles = dataFiles
        self.settings = settings
        self.vocabulary = vocabulary
        self.warnings = warnings
        self.nodeCount = nodeCount
        self.records = records
        self.enumerations = enumerations
        self.limits = limits
        self.bundledContent = bundledContent
        self.sensitiveData = sensitiveData
    }

    /// The data source a screen names, such as `shop.product`: the source `product` of the data file `shop`.
    public func source(named name: QualifiedName) -> DataDefinition.Source? {
        guard name.parts.count == 2 else { return nil }
        return dataFiles[name.namespace]?.sources[name.member]
    }

    /// The endpoint an action or the settings name, such as `shop.addToCart`.
    public func endpoint(named name: QualifiedName) -> DataDefinition.Endpoint? {
        guard name.parts.count == 2 else { return nil }
        return dataFiles[name.namespace]?.endpoints[name.member]
    }

    /// Whether the value the screen `screen` reads as `data.<name>` is personal data as a whole, as the validator
    /// proved: its source says so, its endpoint says its every response is, or the screen asks for it with a
    /// sensitive value, so what comes back is as sensitive as what was sent. A field its record marks sensitive is
    /// sensitive whatever this says. False for a name the screen doesn't read.
    public func isSensitive(data name: Identifier, on screen: Identifier) -> Bool {
        sensitiveData[screen]?.contains(name) ?? false
    }

    /// Whether what `effect` gives its `then` as `result` is personal data as a whole, by the rule the validator
    /// proved the app's flows with, so a renderer carries it into `then` and never decides it itself.
    ///
    /// `api.send`'s response is as its endpoint's `sensitive` key says: sensitive when the key says so or is missing,
    /// and, when it says the response is plain, only after a request that sent personal data. A capability's result
    /// is as its registration's ``Capability/ResultSensitivity-swift.enum`` says. An effect that gives `then` no value
    /// of its own, such as a reload or a capability that declares no result, gives nothing sensitive; one that names
    /// an endpoint or a capability the app doesn't have is treated as personal data. A field the result's type marks
    /// sensitive is sensitive whatever this says.
    ///
    /// - Parameter givenSensitiveArguments: Whether any value the effect was given is personal data.
    public func isResultSensitive(of effect: Action.Effect, givenSensitiveArguments: Bool) -> Bool {
        switch effect {
        case .send(let name, _):
            guard let endpoint = endpoint(named: name) else { return true }
            return endpoint.isResponseSensitive(sentSensitiveValue: givenSensitiveArguments, readBy: .send)
        case .capability(let name, _):
            guard let capability = vocabulary.capabilities[name] else { return true }
            return capability.result != nil
                && capability.resultSensitivity.isSensitive(givenSensitiveArguments: givenSensitiveArguments)
        default:
            return false
        }
    }

    /// The content of a static source, as bundled with the app and checked against its type; nil for a source that
    /// isn't static.
    public func bundledContent(of name: QualifiedName) -> Value? {
        guard case .bundled(let file, _)? = source(named: name)?.origin else { return nil }
        return bundledContent[file]
    }

    /// The value state starts with, and goes back to when reset: its declaration's initial literal, as a value of its
    /// type.
    public func initialValue(of declaration: StateDeclaration) -> Value {
        var reader = contentReader
        return reader.read(declaration.initial, as: declaration.type) ?? .null
    }

    /// The bundled value of every setting, by key: what formulas read until verified remote values replace some.
    public var settingsDefaults: [Identifier: Value] {
        var reader = contentReader
        var values: [Identifier: Value] = [:]
        for (key, setting) in settings?.values ?? [:] {
            values[key] = reader.read(setting.defaultValue, as: setting.kind.valueType) ?? .null
        }
        return values
    }

    /// A reader of content held to this app's types, image hosts and limits.
    var contentReader: ContentReader {
        ContentReader(
            records: records,
            enumerations: enumerations,
            imageHosts: Set(manifest.imageHosts),
            limits: limits
        )
    }
}
