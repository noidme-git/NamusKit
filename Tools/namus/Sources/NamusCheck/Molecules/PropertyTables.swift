/// The tables of properties of chapter 8 (8.8.1, 8.8.2, 8.8.5, 8.11): what value each property of a declaration,
/// an entry or an alert takes, and which properties each must give. A rule that requires a property only
/// sometimes, such as a link's `params`, belongs to the section that states it.
enum PropertyTables {
    /// What a property's value is expected to be.
    enum Value: Hashable, Sendable {
        /// A value of a type; `constant` when the table says so (8.5.7).
        case typed(StaticType, constant: Bool)
        /// A string literal.
        case stringLiteral
        /// A string literal whose interpolations each name a parameter: a link's `url`, which names the keys of its
        /// `params`, or an endpoint's `path` (8.8.1, 8.8.5).
        case url
        /// A list of string literals.
        case stringLiterals
        /// A string literal that names what `StringName` says (8.4.3).
        case named(StringName)
        /// A list of string literals, each of which names what `StringName` says.
        case namedList(StringName)
        /// A root: a call, with no arguments, of a screen with no parameters (8.8.1).
        case rootScreen
        /// A screen's name, written without arguments.
        case screenName
        /// A map literal from string literals to values of a kind, which only such a property takes (8.8.1).
        case map(MapValue)
        /// A built-in record (8.5.1), its fields labelled.
        case record(BuiltInRecord)
        /// A construct a later revision defines (chapter 10), named as its message names it.
        case later(String)
    }

    /// What the values of a property's map literal are; its keys are string literals (8.8.1, 8.8.5).
    enum MapValue: Hashable, Sendable {
        /// A `LinkParameter` case: a link's `params`.
        case linkParameter
        /// A string literal, or an interpolation that names a parameter: an endpoint's `query`.
        case queryValue
        /// The name of a parameter: an endpoint's `body`.
        case parameterName
    }

    /// A table of properties: the section that defines it, the value each takes, and those that every declaration or
    /// entry of the table gives.
    struct Table: Sendable {
        /// The section that defines the table, which a value of the wrong form names as its rule (7.1).
        let rule: String
        /// The value each property takes, by its name.
        let values: [String: Value]
        /// The properties that are always required (8.8): one that is missing is N0403.
        let required: [String]
    }

    /// The properties of the manifest (8.8.1). `edition` and `root` are required by rules of their own; `locales`
    /// and `stringTable` take a value when left out: `[sourceLocale]` and the app's name.
    static let manifest = Table(rule: "8.8.1", values: [
        "edition": .typed(.integer, constant: true), "sourceLocale": .stringLiteral, "locales": .stringLiterals,
        "stringTable": .stringLiteral, "theme": .named(.theme), "themeChoices": .namedList(.theme),
        "root": .rootScreen, "imageHosts": .stringLiterals, "settings": .named(.settingsFile)
    ], required: ["sourceLocale", "theme"])

    /// The properties of each entry word of the manifest (8.8.1).
    static let entries: [String: Table] = [
        "tab": Table(rule: "8.8.1", values: [
            "title": .typed(.text, constant: false), "systemImage": .stringLiteral, "root": .rootScreen,
            "badge": .typed(.optional(.integer), constant: false),
            "role": .typed(.builtInEnumeration(.tabRole), constant: true)
        ], required: ["root", "systemImage", "title"]),
        "backend": Table(rule: "8.8.1", values: [
            "baseURL": .stringLiteral, "route": .typed(.builtInEnumeration(.route), constant: true),
            "credential": .stringLiteral, "writeBudget": .record(.writeBudget),
            "allowsSensitive": .typed(.bool, constant: true)
        ], required: ["baseURL", "route"]),
        "link": Table(rule: "8.8.1", values: [
            "url": .url, "params": .map(.linkParameter),
            "opens": .typed(.builtInEnumeration(.linkDestination), constant: true)
        ], required: ["url"]),
        "deepLink": Table(rule: "8.8.1", values: [
            "screen": .screenName, "confirm": .typed(.text, constant: false)
        ], required: ["screen"])
    ]

    /// The properties of a screen (8.8.2).
    static let screen = Table(rule: "8.8.2", values: [
        "title": .typed(.text, constant: false),
        "titleDisplay": .typed(.builtInEnumeration(.titleDisplay), constant: true),
        "search": .record(.search), "componentTokens": .later("`componentTokens`")
    ], required: [])

    /// The properties of an alert (8.8.2, 8.11).
    static let alert = Table(rule: "8.8.2", values: [
        "title": .typed(.text, constant: false), "message": .typed(.text, constant: false),
        "style": .typed(.builtInEnumeration(.alertStyle), constant: true)
    ], required: ["title"])

    /// The properties of an endpoint (8.8.5). Which of them each endpoint takes is ``endpointUses``.
    static let endpoint = Table(rule: "8.8.5", values: [
        "backend": .typed(.entries(.backend), constant: true), "provider": .named(.provider),
        "socket": .typed(.entries(.backend), constant: true), "bundled": .stringLiteral,
        "method": .typed(.builtInEnumeration(.method), constant: true), "path": .url,
        "query": .map(.queryValue), "body": .map(.parameterName), "cache": .record(.cache),
        "pageSize": .typed(.integer, constant: true),
        "maxResponseBytes": .typed(.integer, constant: true), "isIdempotent": .typed(.bool, constant: true),
        "timeout": .typed(.duration, constant: true)
    ], required: [])

    /// Which endpoints take a property (8.8.5), beyond the four that say where the data comes from.
    enum EndpointUse: Hashable, Sendable {
        /// Only an endpoint with `backend`; `required` when each of them gives it.
        case backend(required: Bool)
        /// Only an endpoint with `backend` or `socket`, and each of them gives it.
        case backendOrSocket
        /// Only a source endpoint.
        case sourceEndpoint
    }

    /// Where each property of an endpoint goes (8.8.5); one that isn't listed is one of the four kinds.
    static let endpointUses: [String: EndpointUse] = [
        "method": .backend(required: true), "path": .backendOrSocket, "query": .backend(required: false),
        "body": .backend(required: false), "cache": .sourceEndpoint, "pageSize": .sourceEndpoint,
        "maxResponseBytes": .backend(required: false), "isIdempotent": .backend(required: false),
        "timeout": .backend(required: false)
    ]

    /// The bounds of an endpoint's integer values (8.8.5), outside which a value is N0110: the 8 MB of 0.1 §16 is
    /// 8,388,608 bytes.
    static let endpointBounds: [String: ClosedRange<Int>] = ["pageSize": 1...500, "maxResponseBytes": 1024...8_388_608]

    /// A field of a built-in record (8.5.1).
    struct RecordField: Sendable {
        /// Its label.
        let name: String
        /// Its type.
        let type: StaticType
        /// Whether it takes a constant (8.5.7).
        let isConstant: Bool

        /// The field `name` of type `type`.
        init(_ name: String, _ type: StaticType, constant: Bool) {
            self.name = name
            self.type = type
            isConstant = constant
        }
    }

    /// The fields of each built-in record (8.5.1), in order.
    static let records: [BuiltInRecord: [RecordField]] = [
        .cache: [
            RecordField("maxAge", .duration, constant: true),
            RecordField("storage", .builtInEnumeration(.cacheStorage), constant: true)
        ],
        .search: [RecordField("text", .string, constant: false), RecordField("prompt", .text, constant: false)],
        .toolbarItem: [RecordField("placement", .builtInEnumeration(.toolbarPlacement), constant: true)],
        .writeBudget: [
            RecordField("burst", .integer, constant: true), RecordField("refillPerSecond", .number, constant: true)
        ]
    ]

    /// The modifiers of 8.9.3, `componentTokens` included, as the candidates of an unknown one (8.4.3).
    static let modifiers: [String] = [
        "a11y", "componentTokens", "disabled", "fallback", "frame", "id", "legibilityScrim", "padding",
        "privacySensitive", "skeleton", "surface"
    ]
}
