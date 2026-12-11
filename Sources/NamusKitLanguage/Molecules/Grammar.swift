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
    static let rendererVersion = StringRule.regex(
        "a renderer version: major.minor.patch",
        "^[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}$"
    )
    static let hostPattern = "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+"
    static let host = StringRule.regex("a host name in lowercase, such as img.example.com", "^\(hostPattern)$")
    static let baseURL = StringRule.regex(
        "an https URL with a host, an optional port and path, ending in /, such as https://api.example.com/v1/",
        "^https://\(hostPattern)(:[0-9]{1,5})?(/[A-Za-z0-9._~-]+)*/$",
        maximumLength: 512
    )
    static let linkTemplate = StringRule.regex(
        "an https URL with a host and a path whose segments are fixed or a whole {parameter}, with no query, user "
            + "or port, such as https://help.example.com/articles/{articleID}",
        "^https://\(hostPattern)(/([A-Za-z0-9._~-]+|\\{[a-z][A-Za-z0-9]{0,47}\\}))*/?$",
        maximumLength: 512
    )
    static let deepLinkPattern = StringRule.regex(
        "a URL pattern: a scheme, ://, and a path with {parameters}, such as shop://product/{productID}",
        "^[a-z][a-z0-9+.-]{0,31}://[A-Za-z0-9/{}._-]+$",
        maximumLength: 200
    )
    static let pathSegment = StringRule.regex(
        "a path segment: 1 to 64 unreserved URL characters",
        "^[A-Za-z0-9._~-]{1,64}$"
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

    // MARK: Shared shapes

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
                                        .choice(Node.Modifiers.Edge.allCases.map(\.rawValue)),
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
                            .optionalKey("alignment", .choice(Node.Modifiers.Alignment.allCases.map(\.rawValue)))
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
        return .tagged(TaggedShape(tag: "do", cases: cases, otherwise: (qualifiedName, effect([with]))))
    }

    // MARK: Files

    /// The keys every file begins with.
    static func header(_ kind: String) -> [ObjectShape.Field] {
        [.key("namus", .reference("version")), .key("kind", .constant(kind)), .key("id", .reference("identifier"))]
    }

    /// The root shape of each file kind.
    static let files: [String: Shape] = [
        "app": app, "screen": screen, "fragment": fragment, "theme": theme, "data": data, "settings": settings,
        "lock": lock
    ]

    /// The file kinds, in the order the schemas are listed.
    static let kinds = ["app", "screen", "fragment", "theme", "data", "settings", "lock"]

    static let app: Shape = .object(ObjectShape(header("app") + [
        .key("minimumRenderer", .reference("version")),
        .key("strings", .object(ObjectShape([
            .key("table", .string(tableName)),
            .key("locales", .list(.string(locale), minimum: 1, maximum: 64, isUnique: true))
        ]))),
        .key("theme", .object(ObjectShape([
            .key("default", .reference("identifier")),
            .optionalKey("choices", .list(.reference("identifier"), maximum: 8, isUnique: true))
        ]))),
        .key("navigation", .object(ObjectShape([
            .optionalKey("stack", .object(ObjectShape([.key("root", .reference("identifier"))]))),
            .optionalKey("tabs", .list(.object(ObjectShape([
                .key("id", .reference("identifier")),
                .key("title", .reference("words")),
                .key("systemImage", .string(systemImage)),
                .key("root", .reference("identifier")),
                .optionalKey("badge", .reference("formula")),
                .optionalKey("role", .choice(["search"]))
            ])), minimum: 2, maximum: 6))
        ], exactlyOne: [["stack"], ["tabs"]]))),
        .optionalKey("state", .reference("state")),
        .optionalKey("capabilities", .list(.reference("qualifiedName"), maximum: 128, isUnique: true)),
        .optionalKey("backends", .map(keys: identifier, values: .object(ObjectShape([
            .key("baseURL", .string(baseURL)),
            .optionalKey("credential", .reference("identifier")),
            .key("route", .choice(AppManifest.Route.allCases.map(\.rawValue))),
            .optionalKey("writes", .object(ObjectShape([
                .key("burst", .integer(minimum: 1, maximum: 1_000)),
                .key("perSecond", .number(minimum: 0, maximum: 100, exclusiveMinimum: true))
            ]))),
            .optionalKey("allowsSensitive", .boolean)
        ])), minimum: 0, maximum: Limits.standard.backends)),
        .optionalKey("images", .object(ObjectShape([
            .optionalKey("hosts", .list(.string(host), maximum: Limits.standard.imageHosts, isUnique: true))
        ]))),
        .optionalKey("links", .map(keys: identifier, values: .object(ObjectShape([
            .key("url", .string(linkTemplate)),
            .optionalKey("params", .map(
                keys: identifier,
                values: .choice(AppManifest.Link.ParameterKind.allCases.map(\.rawValue)),
                minimum: 0,
                maximum: 4
            )),
            .optionalKey("opens", .choice(AppManifest.Link.Destination.allCases.map(\.rawValue)))
        ])), minimum: 0, maximum: Limits.standard.links)),
        .optionalKey("deepLinks", .list(.object(ObjectShape([
            .key("pattern", .string(deepLinkPattern)),
            .key("screen", .reference("identifier")),
            .optionalKey("confirm", .reference("words"))
        ])), maximum: Limits.standard.deepLinks)),
        .optionalKey("settings", .reference("identifier"))
    ]))

    static let screenFields: [ObjectShape.Field] = [
        .optionalKey("title", .reference("text")),
        .optionalKey("titleDisplay", .choice(ScreenDefinition.TitleDisplay.allCases.map(\.rawValue))),
        .optionalKey("params", .reference("parameters")),
        .optionalKey("state", .map(
            keys: identifier,
            values: .reference("stateDeclaration"),
            minimum: 0,
            maximum: Limits.standard.screenState
        )),
        .optionalKey("data", .map(keys: identifier, values: .object(ObjectShape([
            .key("source", .reference("qualifiedName")),
            .optionalKey("with", .reference("with"))
        ])), minimum: 0, maximum: 16)),
        .optionalKey("actions", .map(keys: identifier, values: .reference("actions"), minimum: 0, maximum: 32)),
        .optionalKey("alerts", .map(keys: identifier, values: .object(ObjectShape([
            .key("title", .reference("text")),
            .optionalKey("message", .reference("text")),
            .optionalKey("style", .choice(ScreenDefinition.Alert.Style.allCases.map(\.rawValue))),
            .key("buttons", .list(.object(ObjectShape([
                .key("title", .reference("words")),
                .optionalKey("role", .choice(ScreenDefinition.Alert.Role.allCases.map(\.rawValue))),
                .optionalKey("do", .reference("actions"))
            ])), minimum: 1, maximum: 4))
        ])), minimum: 0, maximum: 16)),
        .optionalKey("toolbar", .list(.object(ObjectShape([
            .key("placement", .choice(ScreenDefinition.ToolbarPlacement.allCases.map(\.rawValue))),
            .key("item", .reference("node"))
        ])), maximum: 6)),
        .optionalKey("search", .object(ObjectShape([
            .key("text", .reference("binding")),
            .key("prompt", .reference("words"))
        ]))),
        .optionalKey("on", .object(ObjectShape(ScreenDefinition.Event.allCases.map {
            .optionalKey($0.rawValue, .reference("actions"))
        }))),
        .key("body", .reference("node")),
        .optionalKey("bottomBar", .reference("node")),
        .optionalKey("componentTokens", .reference("componentTokens"))
    ]

    static let screen: Shape = .object(ObjectShape(header("screen") + screenFields))

    static let fragment: Shape = .object(ObjectShape(header("fragment") + [
        .optionalKey("params", .reference("parameters")),
        .key("body", .reference("node"))
    ]))

    static let theme: Shape = .object(ObjectShape(header("theme") + [
        .key("family", .choice(ThemeDefinition.Family.allCases.map(\.rawValue))),
        .key("brand", .object(ObjectShape([
            .key("accent", .string(color)),
            .optionalKey("success", .string(color)),
            .optionalKey("warning", .string(color)),
            .optionalKey("danger", .string(color)),
            .optionalKey("tintsSurfaces", .boolean),
            .optionalKey("typography", .object(ObjectShape([
                .optionalKey("design", .choice(ThemeDefinition.TypeDesign.allCases.map(\.rawValue)))
            ])))
        ]))),
        .optionalKey("components", .reference("componentTokens"))
    ]))

    static let pathPart: Shape = .oneOf([
        .string(pathSegment),
        .object(ObjectShape([.key("param", .reference("identifier"))]))
    ])

    static let data: Shape = .object(ObjectShape(header("data") + [
        .optionalKey("types", .map(keys: typeName, values: .oneOf([
            .map(keys: identifier, values: .reference("type"), minimum: 1, maximum: 64),
            .object(ObjectShape([
                .key("enum", .list(.reference("identifier"), minimum: 1, maximum: 64, isUnique: true))
            ]))
        ]), minimum: 0, maximum: 64)),
        .optionalKey("endpoints", .map(keys: identifier, values: .object(ObjectShape([
            .key("backend", .reference("identifier")),
            .key("method", .choice(DataDefinition.Method.allCases.map(\.rawValue))),
            .key("path", .list(pathPart, minimum: 1, maximum: 8)),
            .optionalKey("params", .reference("parameters")),
            .optionalKey("query", .map(keys: pathSegment, values: .oneOf([
                .text("a fixed query value of at most 256 characters", maximum: 256),
                .object(ObjectShape([.key("param", .reference("identifier"))]))
            ]), minimum: 0, maximum: 16)),
            .optionalKey("body", .map(
                keys: identifier,
                values: .object(ObjectShape([.key("param", .reference("identifier"))])),
                minimum: 0,
                maximum: 32
            )),
            .key("response", .reference("type")),
            .optionalKey("maxResponseBytes", .integer(minimum: 1_024, maximum: Limits.standard.declaredResponseBytes)),
            .optionalKey("isIdempotent", .boolean),
            .optionalKey("timeout", .reference("duration"))
        ])), minimum: 0, maximum: 64)),
        .optionalKey("sources", .map(keys: identifier, values: .object(ObjectShape([
            .optionalKey("endpoint", .reference("identifier")),
            .optionalKey("provider", .reference("qualifiedName")),
            .optionalKey("socket", .object(ObjectShape([
                .key("backend", .reference("identifier")),
                .key("path", .list(.string(pathSegment), maximum: 8)),
                .key("message", .reference("type"))
            ]))),
            .optionalKey("static", .string(staticFile)),
            .optionalKey("staticType", .reference("type")),
            .optionalKey("cache", .object(ObjectShape([
                .optionalKey("maxAge", .reference("duration")),
                .optionalKey("storage", .choice(DataDefinition.Storage.allCases.map(\.rawValue)))
            ]))),
            .optionalKey("pageSize", .integer(minimum: 1, maximum: 500)),
            .optionalKey("sensitive", .boolean)
        ], exactlyOne: [["endpoint"], ["provider"], ["socket"], ["static", "staticType"]])), minimum: 0, maximum: 64))
    ]))

    static let settings: Shape = .object(
        ObjectShape(
            header("settings") + [
                .key(
                    "values",
                    .map(
                        keys: identifier,
                        values: .object(
                            ObjectShape([
                                .key("type", .choice(SettingsDefinition.Kind.allCases.map(\.rawValue))),
                                .key("default", .reference("literal")),
                                .optionalKey(
                                    "range",
                                    .list(
                                        .number(minimum: nil, maximum: nil, exclusiveMinimum: false),
                                        minimum: 2,
                                        maximum: 2
                                    )
                                ),
                                .optionalKey("choices", .list(.reference("identifier"), maximum: 16, isUnique: true)),
                                .optionalKey("maxLength", .integer(minimum: 1, maximum: 1_024)),
                                .optionalKey("remote", .boolean)
                            ])
                        ),
                        minimum: 0,
                        maximum: 256
                    )
                ),
                .optionalKey(
                    "remote",
                    .object(
                        ObjectShape([
                            .key("endpoint", .reference("qualifiedName")),
                            .key("signedBy", .string(publicKey)),
                            .key("refresh", .reference("duration"))
                        ])
                    )
                )
            ]
        )
    )

    static let lock: Shape = .object(ObjectShape([
        .key("namus", .reference("version")),
        .key("kind", .constant("lock")),
        .key("renderer", .string(rendererVersion)),
        .key("files", .map(keys: lockPath, values: .string(fileHash), minimum: 1, maximum: Limits.standard.files))
    ]))
}
