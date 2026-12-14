/// The tables of properties of chapter 8 (8.8.1, 8.8.2, 8.8.5, 8.11): what value each property of a declaration,
/// an entry or an alert takes. The rules about which are required belong to the sections that give the tables;
/// the check reads the tables to know what each value is expected to be.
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
        /// A call, with no arguments, of a screen with no parameters.
        case screenCall
        /// A screen's name, written without arguments.
        case screenName
        /// A map literal from string literals to values of a kind, which only such a property takes (8.8.1).
        case map(MapValue)
        /// A built-in record (8.5.1), its fields labelled.
        case record(BuiltInRecord)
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

    /// The properties of the manifest (8.8.1).
    static let manifest: [String: Value] = [
        "edition": .typed(.integer, constant: true), "sourceLocale": .stringLiteral, "locales": .stringLiterals,
        "stringTable": .stringLiteral, "theme": .stringLiteral, "themeChoices": .stringLiterals,
        "root": .screenCall, "imageHosts": .stringLiterals, "settings": .stringLiteral
    ]

    /// The properties of each entry word of the manifest (8.8.1).
    static let entries: [String: [String: Value]] = [
        "tab": [
            "title": .typed(.text, constant: false), "systemImage": .stringLiteral, "root": .screenCall,
            "badge": .typed(.optional(.integer), constant: false),
            "role": .typed(.builtInEnumeration(.tabRole), constant: true)
        ],
        "backend": [
            "baseURL": .stringLiteral, "route": .typed(.builtInEnumeration(.route), constant: true),
            "credential": .stringLiteral, "writeBudget": .record(.writeBudget),
            "allowsSensitive": .typed(.bool, constant: true)
        ],
        "link": [
            "url": .url, "params": .map(.linkParameter),
            "opens": .typed(.builtInEnumeration(.linkDestination), constant: true)
        ],
        "deepLink": ["screen": .screenName, "confirm": .typed(.text, constant: false)]
    ]

    /// The properties of a screen (8.8.2).
    static let screen: [String: Value] = [
        "title": .typed(.text, constant: false),
        "titleDisplay": .typed(.builtInEnumeration(.titleDisplay), constant: true),
        "search": .record(.search)
    ]

    /// The properties of an alert (8.11).
    static let alert: [String: Value] = [
        "title": .typed(.text, constant: false), "message": .typed(.text, constant: false),
        "style": .typed(.builtInEnumeration(.alertStyle), constant: true)
    ]

    /// The properties of an endpoint (8.8.5).
    static let endpoint: [String: Value] = [
        "backend": .typed(.entries(.backend), constant: true), "provider": .stringLiteral,
        "socket": .typed(.entries(.backend), constant: true), "bundled": .stringLiteral,
        "method": .typed(.builtInEnumeration(.method), constant: true), "path": .url,
        "query": .map(.queryValue), "body": .map(.parameterName), "cache": .record(.cache),
        "pageSize": .typed(.integer, constant: true),
        "maxResponseBytes": .typed(.integer, constant: true), "isIdempotent": .typed(.bool, constant: true),
        "timeout": .typed(.duration, constant: true)
    ]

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
