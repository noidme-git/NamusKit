extension Grammar {
    // MARK: Files

    /// The keys every file begins with.
    static func header(_ kind: String) -> [ObjectShape.Field] {
        [
            .key(FileFormat.versionKey, .reference("version")),
            .key("kind", .constant(kind)),
            .key("id", .reference("identifier"))
        ]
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
            .optionalKey("writeBudget", .object(ObjectShape([
                .key("burst", .integer(minimum: 1, maximum: 1_000)),
                .key("refillPerSecond", .number(minimum: 0, maximum: 100, exclusiveMinimum: true))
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

    /// A record's field: its type, or its type and whether it holds personal data.
    static let recordField: Shape = .oneOf([
        .reference("type"),
        .object(ObjectShape([.key("type", .reference("type")), .optionalKey("sensitive", .boolean)]))
    ])

    static let data: Shape = .object(ObjectShape(header("data") + [
        .optionalKey("types", .map(keys: typeName, values: .oneOf([
            .map(keys: identifier, values: recordField, minimum: 1, maximum: 64),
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
            .optionalKey("sensitive", .boolean),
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
        .key(FileFormat.versionKey, .reference("version")),
        .key("kind", .constant("lock")),
        .key("files", .map(keys: lockPath, values: .string(fileHash), minimum: 1, maximum: Limits.standard.files))
    ]))
}
