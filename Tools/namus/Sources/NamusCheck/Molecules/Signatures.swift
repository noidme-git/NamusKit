import NamusSyntax

/// A name a scope holds (spec 8.4.1): what it resolves to, its type, and where it is declared.
struct Symbol: Sendable {
    /// The name.
    let name: String
    /// What it resolves to.
    let resolution: Resolution
    /// Its type; nil when its declaration has an error, so nothing about its type is reported (8.5.5).
    let type: StaticType?
    /// Where it is declared, in the file that declares it.
    let declaredAt: SourceSpan?
    /// Whether 8.4.5 says it is given only to be read, so it must be.
    let mustBeRead: Bool

    /// The path a value of it reads, for narrowing (8.5.8); its name by default.
    let path: String?
    /// What makes a value of it sensitive (8.6): its mark, or what it was given or matched.
    var sensitivity: Sensitivity

    init(
        _ name: String, _ resolution: Resolution, type: StaticType?, at span: SourceSpan?, mustBeRead: Bool = false,
        path: String? = nil, sensitivity: Sensitivity = .plain
    ) {
        self.name = name
        self.resolution = resolution
        self.type = type
        declaredAt = span
        self.mustBeRead = mustBeRead
        self.path = path ?? name
        self.sensitivity = sensitivity
    }
}

/// An endpoint's signature (8.8.5): its parameters, its result, and where its data comes from, which makes a call
/// of it an effect (8.11.2) or the value of a source (8.8.6).
struct EndpointSignature: Sendable {
    /// The bundled content an endpoint reads (8.8.5): the name its `bundled` gives, and where the string literal is.
    struct Bundled: Hashable, Sendable {
        /// The name, which names the project's file `data/<name>.json`.
        let name: String
        /// The library file the literal is in.
        let file: String
        /// The string literal.
        let span: SourceSpan
    }

    /// Its parameters, in order.
    let parameters: [Symbol]
    /// Its result type.
    let result: StaticType?
    /// Where its data comes from: the first of the four properties it gives, or nil when it gives none.
    let kind: EndpointKind?
    /// The case of its `method`, such as `get`, when it gives one.
    let method: String?
    /// Whether its result is marked `sensitive` (8.6).
    let isResultSensitive: Bool
    /// The backend entry its `backend` or its `socket` names.
    let backend: String?
    /// The bundled content it reads, when its `bundled` is a plain string literal.
    let bundled: Bundled?

    /// Whether it has a `backend` property, which makes a call of it an effect (8.11.2).
    var hasBackend: Bool { kind == .backend }

    /// Whether a `source` may read it (8.8.5): one with `backend` and `.get`, a provider, a socket or bundled
    /// content.
    var isSourceEndpoint: Bool {
        switch kind {
        case .backend?: method == "get"
        case nil: false
        default: true
        }
    }
}

/// What the declarations of a project give the bodies that use them: each screen's and component's parameters,
/// each record's fields, each enumeration's cases, each library file's endpoints, the manifest's states and the
/// settings file's values. Their types are resolved once, before any body is checked.
struct Signatures: Sendable {
    /// The parameters of each screen and each component, by its name.
    var parameters: [String: [Symbol]] = [:]
    /// The fields of each record, by its name.
    var fields: [String: [Symbol]] = [:]
    /// The cases of each enumeration of the project and of the vocabulary, by its name.
    var cases: [String: [String]] = [:]
    /// The endpoints of each library file, by its base name and then the endpoint's name.
    var endpoints: [String: [String: EndpointSignature]] = [:]
    /// The manifest's states.
    var appStates: [Symbol] = []
    /// The bounds of each refined state of the manifest, by its name (8.5.3).
    var appStateBounds: [String: Bounds] = [:]
    /// The settings file's values, by name: none when the manifest names no settings file. Nil when the check can't
    /// know them, so a read of one reports nothing more: the manifest can't say which file it names, the file it names
    /// is missing (N0315 at the manifest), or the file can't be read as one (the resource files' own check).
    var settings: [String: StaticType]?
    /// The ids of the theme files.
    var themes: [String] = []
    /// The manifest's `themeChoices`, each a plain string, in order.
    var themeChoices: [String] = []
    /// The id of the settings file the project holds: the one the manifest names, or any when it can't say (8.3).
    var settingsFile: String?
    /// The entries of the manifest, by word and then name: `tab`, `backend` and `link`.
    var entries: [EntryWord: [String]] = [:]
    /// The capabilities the manifest's `needs` names (8.8.1).
    var needs: Set<String> = []
    /// The backend entries with `allowsSensitive: true`, which take sensitive values (8.6).
    var sensitiveBackends: Set<String> = []
    /// The manifest's `locales`, each a plain string, in order; `[sourceLocale]` when it is left out (8.8.1).
    var locales: [String] = []
    /// Whether the manifest writes `locales`.
    var localesWritten = false
    /// The manifest's `sourceLocale`, when it is a plain string.
    var sourceLocale: String?
    /// The project's catalog, when the project holds the one the manifest names, by `stringTable` or by the app's
    /// name, and it reads as JSON (8.7.3). A project with no catalog file reads it as the empty catalog.
    var catalog: Catalog?
}

extension Signatures {
    /// Whether a request of `endpoint` may carry a sensitive value (8.6; 0.1 §15): it reads bundled content, or its
    /// backend or its socket's has `allowsSensitive`.
    func takesSensitiveValues(_ endpoint: EndpointSignature) -> Bool {
        switch endpoint.kind {
        case .bundled?: true
        case .backend?, .socket?: endpoint.backend.map(sensitiveBackends.contains) ?? false
        default: false
        }
    }
}
