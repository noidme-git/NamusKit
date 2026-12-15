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

    init(
        _ name: String, _ resolution: Resolution, type: StaticType?, at span: SourceSpan?, mustBeRead: Bool = false,
        path: String? = nil
    ) {
        self.name = name
        self.resolution = resolution
        self.type = type
        declaredAt = span
        self.mustBeRead = mustBeRead
        self.path = path ?? name
    }
}

/// An endpoint's signature (8.8.5): its parameters, its result, and where its data comes from, which makes a call
/// of it an effect (8.11.2) or the value of a source (8.8.6).
struct EndpointSignature: Sendable {
    /// Its parameters, in order.
    let parameters: [Symbol]
    /// Its result type.
    let result: StaticType?
    /// Where its data comes from: the first of the four properties it gives, or nil when it gives none.
    let kind: EndpointKind?
    /// The case of its `method`, such as `get`, when it gives one.
    let method: String?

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
    /// The settings file's values, by name; nil when the project has no settings file the check can read.
    var settings: [String: StaticType]?
    /// The ids of the theme files.
    var themes: [String] = []
    /// The entries of the manifest, by word and then name: `tab`, `backend` and `link`.
    var entries: [EntryWord: [String]] = [:]
    /// The capabilities the manifest's `needs` names (8.8.1).
    var needs: Set<String> = []
    /// The manifest's `locales`, each a plain string, in order.
    var locales: [String] = []
    /// The manifest's `sourceLocale`, when it is a plain string.
    var sourceLocale: String?
    /// The project's catalog, when the manifest names one the project holds and it reads as JSON (8.7.3).
    var catalog: Catalog?
}
