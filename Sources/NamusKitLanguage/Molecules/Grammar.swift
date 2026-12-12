/// The format of every file kind, as shapes: the one source of truth the reader checks and the schema writer exports.
///
/// Shared shapes are named ``definitions`` and referenced by name, which is how a node holds nodes. Each file kind's
/// root is in ``files``.
enum Grammar {
    // MARK: Rules for strings

    static let identifier = StringRule(
        "an identifier: lower camel case ASCII letters and digits, 1 to 48 characters, such as productID",
        pattern: Identifier.pattern,
        matches: { Identifier.isValid($0) }
    )
    static let qualifiedName = StringRule(
        "a qualified name: one to four identifiers joined by dots, such as shop.product",
        pattern: QualifiedName.pattern,
        matches: { QualifiedName.isValid($0) }
    )
    /// A capability's name: a qualified name of two to four parts, outside the areas of the language's own actions.
    static let capabilityName = StringRule(
        "a capability's qualified name, such as message.send, outside the language's own areas ("
            + Action.builtInAreas.sorted().joined(separator: ", ") + ")",
        pattern: "^[a-z][A-Za-z0-9]{0,47}(\\.[a-z][A-Za-z0-9]{0,47}){1,3}$",
        excludedPattern: "^(" + Action.builtInAreas.sorted().joined(separator: "|") + ")\\.",
        matches: { QualifiedName.isValid($0) && $0.contains(".") && Action.isCapabilityName($0) }
    )
    static let componentType = StringRule(
        "a component type: an upper camel case Swift type name, optionally after app., such as ListRow",
        pattern: ComponentType.pattern,
        matches: { ComponentType.isValid($0) }
    )
    static let stringKey = StringRule(
        "a string key: lower camel case parts joined by dots, such as product.addToCart",
        pattern: StringKey.pattern,
        maximumLength: StringKey.maximumLength,
        matches: { StringKey.isValid($0) }
    )
    static let statePath = StringRule(
        "a state path: screen. or app. and a declared key, such as screen.quantity",
        pattern: StatePath.pattern,
        matches: { StatePath($0) != nil }
    )
    static let version = StringRule(
        "a version: major.minor, such as 0.1",
        pattern: FormatVersion.pattern,
        matches: { FormatVersion($0) != nil }
    )
    static let type = StringRule(
        "a type: a built-in name or an upper camel case record or enumeration, optionally in list<…>, optionally "
            + "followed by ?, such as list<Product>?",
        pattern: ValueType.pattern,
        maximumLength: 120,
        matches: { ValueType(parsing: $0) != nil }
    )
    static let typeName = StringRule(
        "a type name: upper camel case, 1 to 48 characters, such as Product",
        pattern: "^[A-Z][A-Za-z0-9]{0,47}$",
        matches: { ASCII.isUpperCamelCase(Array($0.utf8), maximum: Identifier.maximumLength) }
    )
    static let duration = StringRule(
        "a duration in ISO 8601: PnD, or PT with hours, minutes and seconds, such as PT5M",
        pattern: "^P([0-9]{1,4}D|T([0-9]{1,4}H([0-9]{1,4}M)?([0-9]{1,6}S)?|[0-9]{1,4}M([0-9]{1,6}S)?|[0-9]{1,6}S))$",
        matches: { DurationText.duration(from: $0) != nil }
    )
    static let color = StringRule.regex("a colour: # and six uppercase hex digits, such as #6B4FD8", "^#[0-9A-F]{6}$")
    static let systemImage = StringRule.regex(
        "an SF Symbol name, such as checkmark.circle",
        "^[a-z0-9]+(\\.[a-z0-9]+){0,5}$"
    )
    static let locale = StringRule.regex(
        "a locale: a language, optionally a script and a region, such as en, hi or pt-BR",
        "^[a-z]{2,3}(-[A-Z][a-z]{3})?(-[A-Z]{2})?$"
    )
    static let tableName = StringRule.regex(
        "a String Catalog table: upper camel case, such as Namus",
        "^[A-Z][A-Za-z0-9]{0,31}$"
    )
    static let hostPattern = "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+"
    /// A path segment of unreserved characters that isn't only dots, so never `.` or `..`.
    static let segmentPattern = "\\.*[A-Za-z0-9_~-][A-Za-z0-9._~-]*"
    static let host = StringRule.regex("a host name in lowercase, such as img.example.com", "^\(hostPattern)$")
    static let baseURL = StringRule.regex(
        "an https URL with a host, an optional port and path, ending in /, such as https://api.example.com/v1/; no "
            + "segment is only dots",
        "^https://\(hostPattern)(:[0-9]{1,5})?(/\(segmentPattern))*/$",
        maximumLength: 512
    )
    static let linkTemplate = StringRule.regex(
        "an https URL with a host and a path whose segments are fixed or a whole {parameter}, with no query, user "
            + "or port, such as https://help.example.com/articles/{articleID}; no segment is only dots",
        "^https://\(hostPattern)(/(\(segmentPattern)|\\{[a-z][A-Za-z0-9]{0,47}\\}))*/?$",
        maximumLength: 512
    )
    static let deepLinkPattern = StringRule.regex(
        "a URL pattern: a scheme, ://, and a path with {parameters}, such as shop://product/{productID}",
        "^[a-z][a-z0-9+.-]{0,31}://[A-Za-z0-9/{}._-]+$",
        maximumLength: 200
    )
    static let pathSegment = StringRule.regex(
        "a path segment: 1 to 64 unreserved URL characters, not only dots",
        "^\(segmentPattern)$",
        maximumLength: 64
    )
    static let staticFile = StringRule.regex(
        "a bundled JSON file beside the data file, such as helplines.json",
        "^[a-z][A-Za-z0-9-]{0,47}\\.json$"
    )
    static let publicKey = StringRule.regex(
        "an Ed25519 public key: 43 characters of base64url",
        "^[A-Za-z0-9_-]{43}$"
    )
    static let fileHash = StringRule.regex(
        "a file hash: sha256- and 43 characters of base64url",
        "^sha256-[A-Za-z0-9_-]{43}$"
    )
    static let lockPath = StringRule.regex(
        "a path in the project: names of letters, digits, _ and -, with dots only between them, joined by /",
        "^[A-Za-z][A-Za-z0-9_-]*(\\.[A-Za-z0-9_-]+)*(/[A-Za-z][A-Za-z0-9_-]*(\\.[A-Za-z0-9_-]+)*)*$",
        maximumLength: 128
    )
    static let comment = StringRule.length("a comment of at most 1,000 characters", maximum: 1_000)
}

// MARK: Shared shapes

extension Grammar {
    /// The shared shapes, by name. Each becomes a `$defs` entry of the common schema.
    static let definitions: [String: Shape] = [
        "version": .string(version),
        "identifier": .string(identifier),
        "qualifiedName": .string(qualifiedName),
        "componentType": .string(componentType),
        "stringKey": .string(stringKey),
        "statePath": .string(statePath),
        "duration": .string(duration),
        "type": .string(type),
        "literal": .oneOf([
            .null, .boolean, .number(minimum: nil, maximum: nil, exclusiveMinimum: false),
            .text("a string of at most 4,096 characters", maximum: Limits.standard.literalLength),
            .list(.reference("literal"), maximum: 64)
        ]),
        "formula": .object(ObjectShape([
            .key("=", .text("a formula of at most 512 characters", minimum: 1, maximum: Limits.standard.formulaLength))
        ])),
        "words": .object(ObjectShape([
            .key("string", .reference("stringKey")),
            .optionalKey("args", .list(.reference("argument"), maximum: 8))
        ])),
        "verbatim": .object(ObjectShape([
            .key("verbatim", .text("untranslated words of 1 to 200 characters", minimum: 1, maximum: 200))
        ])),
        "binding": .object(ObjectShape([.key("bind", .reference("statePath"))])),
        "argument": .oneOf([.reference("literal"), .reference("formula")]),
        "text": .oneOf([.reference("words"), .reference("verbatim"), .reference("formula")]),
        "value": .oneOf([
            .reference("literal"), .reference("formula"), .reference("words"), .reference("verbatim"),
            .reference("binding")
        ]),
        "with": .map(keys: identifier, values: .reference("argument"), minimum: 0, maximum: 16),
        "stateDeclaration": .object(
            ObjectShape([
                .key("type", .reference("type")),
                .key("initial", .reference("literal")),
                .optionalKey(
                    "range",
                    .list(.number(minimum: nil, maximum: nil, exclusiveMinimum: false), minimum: 2, maximum: 2)
                ),
                .optionalKey("maxLength", .integer(minimum: 1, maximum: Limits.standard.declaredStringLength)),
                .optionalKey("persist", .boolean),
                .optionalKey("sensitive", .boolean)
            ])
        ),
        "action": action,
        "actions": .list(.reference("action"), maximum: Limits.standard.actionsPerList),
        "a11y": .object(ObjectShape([
            .optionalKey("label", .reference("text")),
            .optionalKey("hint", .reference("text")),
            .optionalKey("value", .reference("text")),
            .optionalKey("hidden", .boolean),
            .optionalKey("isHeader", .boolean),
            .optionalKey("combine", .boolean),
            .optionalKey("sortPriority", .integer(minimum: -100, maximum: 100)),
            .optionalKey("actions", .list(.object(ObjectShape([
                .key("name", .reference("text")),
                .key("do", .reference("actions"))
            ])), maximum: 8))
        ])),
        "spacing": .choice(Node.Modifiers.Spacing.allCases.map(\.rawValue)),
        "surfaceRole": .choice(Node.Modifiers.surfaceRoles),
        "flag": .oneOf([.boolean, .reference("formula")]),
        "modifiers": .object(
            ObjectShape([
                .optionalKey(
                    "padding",
                    .oneOf([
                        .reference("spacing"),
                        .object(
                            ObjectShape([
                                .key(
                                    "edges",
                                    .list(
                                        .choice(Node.Modifiers.PaddingEdge.allCases.map(\.rawValue)),
                                        minimum: 1,
                                        maximum: 6,
                                        isUnique: true
                                    )
                                ),
                                .key("amount", .reference("spacing"))
                            ])
                        )
                    ])
                ),
                .optionalKey("surface", .oneOf([.reference("surfaceRole"), .reference("formula")])),
                .optionalKey(
                    "frame",
                    .object(
                        ObjectShape([
                            .optionalKey("width", .choice(Node.Modifiers.Sizing.allCases.map(\.rawValue))),
                            .optionalKey("height", .choice(Node.Modifiers.Sizing.allCases.map(\.rawValue))),
                            .optionalKey("alignment", .choice(Node.Modifiers.ContentAlignment.allCases.map(\.rawValue)))
                        ])
                    )
                ),
                .optionalKey("disabled", .reference("flag")),
                .optionalKey("concealed", .reference("flag")),
                .optionalKey("skeleton", .reference("flag")),
                .optionalKey("privacySensitive", .boolean),
                .optionalKey("legibilityScrim", .choice(Node.Modifiers.ScrimEdge.allCases.map(\.rawValue))),
                .optionalKey("componentTokens", .reference("componentTokens"))
            ])
        ),
        "componentTokens": .map(
            keys: identifier,
            values: .map(keys: identifier, values: .reference("literal"), minimum: 0, maximum: 64),
            minimum: 0,
            maximum: 32
        ),
        "node": .object(ObjectShape([
            .key("type", .reference("componentType")),
            .optionalKey("id", .reference("identifier")),
            .optionalKey("if", .reference("formula")),
            .optionalKey("props", .map(keys: identifier, values: .reference("value"), minimum: 0, maximum: 32)),
            .optionalKey("modifiers", .reference("modifiers")),
            .optionalKey("a11y", .reference("a11y")),
            .optionalKey("on", .map(keys: identifier, values: .reference("actions"), minimum: 0, maximum: 8)),
            .optionalKey("children", .list(.reference("node"), maximum: Limits.standard.children)),
            .optionalKey("slots", .map(keys: identifier, values: .reference("node"), minimum: 0, maximum: 8)),
            .optionalKey("fallback", .reference("node"))
        ])),
        "parameters": .map(keys: identifier, values: .reference("type"), minimum: 0, maximum: 16),
        "state": .map(
            keys: identifier,
            values: .reference("stateDeclaration"),
            minimum: 0,
            maximum: Limits.standard.appState
        )
    ]

    /// An action: its `do` chooses its keys. Every action may have `if`, `then`, `catch` and `finally`.
    static var action: Shape {
        func effect(_ fields: [ObjectShape.Field]) -> ObjectShape {
            ObjectShape([.key("do", .string(qualifiedName)), .optionalKey("if", .reference("formula"))] + fields + [
                .optionalKey("then", .reference("actions")),
                .optionalKey("catch", .reference("actions")),
                .optionalKey("finally", .reference("actions"))
            ])
        }
        let with = ObjectShape.Field.optionalKey("with", .reference("with"))
        let cases: [(value: String, shape: ObjectShape)] = [
            ("state.set", effect([.key("path", .reference("statePath")), .key("value", .reference("argument"))])),
            ("state.reset", effect([.key("path", .reference("statePath"))])),
            ("navigate.push", effect([.key("screen", .reference("identifier")), with])),
            ("navigate.present", effect([
                .key("screen", .reference("identifier")), with,
                .optionalKey("style", .choice(Action.PresentationStyle.allCases.map(\.rawValue)))
            ])),
            ("navigate.back", effect([])),
            ("navigate.dismiss", effect([])),
            ("navigate.tab", effect([.key("tab", .reference("identifier"))])),
            ("alert.show", effect([.key("alert", .reference("identifier"))])),
            ("data.reload", effect([.key("source", .reference("identifier"))])),
            ("data.loadMore", effect([.key("source", .reference("identifier"))])),
            ("theme.choose", effect([.key("theme", .reference("identifier"))])),
            ("run", effect([.key("actions", .reference("identifier"))])),
            ("api.send", effect([.key("endpoint", .reference("qualifiedName")), with])),
            ("link.open", effect([.key("link", .reference("identifier")), with])),
            ("share.show", ObjectShape(effect([
                .optionalKey("text", .reference("text")), .optionalKey("link", .reference("identifier")), with
            ]).fields, exactlyOne: [["text"], ["link"]])),
            ("permission.request", effect([.key("permission", .choice(SystemPermission.allCases.map(\.rawValue)))]))
        ]
        return .tagged(TaggedShape(tag: "do", cases: cases, otherwise: (capabilityName, effect([with]))))
    }
}
