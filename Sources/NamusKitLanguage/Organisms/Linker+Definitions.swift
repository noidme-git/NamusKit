import CryptoKit
import Foundation
import NamusKitWire

extension Linker {
    // MARK: The manifest

    mutating func checkManifest() {
        let app = manifest.value
        let file = manifest.path
        let root = JSONPointer.root
        if app.minimumRenderer > FormatVersion.current {
            report(
                .rendererTooOld,
                file: file,
                at: root.appending("minimumRenderer"),
                "The app needs renderer \(app.minimumRenderer); this one reads up to \(FormatVersion.current)."
            )
        }
        if project.themes[app.themes.defaultTheme] == nil {
            report(
                .unknownTheme,
                file: file,
                at: root.appending("theme").appending("default"),
                "No theme in themes/ is named \(app.themes.defaultTheme)."
            )
        }
        for (index, choice) in app.themes.choices.enumerated() where project.themes[choice] == nil {
            report(
                .unknownTheme,
                file: file,
                at: root.appending("theme").appending("choices").appending(index),
                "No theme in themes/ is named \(choice)."
            )
        }
        for id in project.screens.keys.sorted() where vocabulary.nativeScreens[id] != nil {
            report(
                .duplicateName,
                file: project.screens[id]?.path ?? file,
                at: root.appending("id"),
                "The app registers a native screen named \(id) too. Rename one of them."
            )
        }

        switch app.navigation {
        case .stack(let rootScreen):
            checkScreenExists(
                rootScreen,
                file: file,
                at: root.appending("navigation").appending("stack").appending("root")
            )
        case .tabs(let tabs):
            let pointer = root.appending("navigation").appending("tabs")
            var seen: Set<Identifier> = []
            for (index, tab) in tabs.enumerated() {
                let tabPointer = pointer.appending(index)
                if !seen.insert(tab.id).inserted {
                    report(
                        .duplicateName,
                        file: file,
                        at: tabPointer.appending("id"),
                        "Each tab has its own id; \(tab.id) is used twice."
                    )
                }
                checkScreenExists(tab.root, file: file, at: tabPointer.appending("root"))
                checkWords(tab.title, in: appContext, file: file, at: tabPointer.appending("title"))
                if let badge = tab.badge {
                    check(
                        badge,
                        fits: .integer,
                        isRequired: false,
                        in: appContext,
                        file: file,
                        at: tabPointer.appending("badge")
                    )
                }
            }
            if tabs.count(where: \.isSearch) > 1 {
                report(.duplicateName, file: file, at: pointer, "One tab at most has the search role.")
            }
        }

        if app.state.count > limits.appState {
            report(
                .outOfRange,
                file: file,
                at: root.appending("state"),
                "The app declares at most \(limits.appState) pieces of state."
            )
        }
        for key in app.state.keys.sorted() {
            if let declaration = app.state[key] {
                checkStateDeclaration(
                    declaration,
                    scope: .app,
                    file: file,
                    at: root.appending("state").appending(key.rawValue)
                )
            }
        }

        for (index, name) in app.capabilities.enumerated()
        where !Capability.builtInNames.contains(name) && vocabulary.capabilities[name] == nil {
            report(
                .capabilityNotRegistered,
                file: file,
                at: root.appending("capabilities").appending(index),
                """
                No kit and nothing in the app's Swift registers \(name), so the app can't use it. Register it, or \
                remove it.
                """
            )
        }

        let counts: [String: (count: Int, maximum: Int)] = [
            "backends": (app.backends.count, limits.backends),
            "images": (app.imageHosts.count, limits.imageHosts),
            "links": (app.links.count, limits.links),
            "deepLinks": (app.deepLinks.count, limits.deepLinks)
        ]
        for (key, (count, maximum)) in counts.sorted(by: { $0.key < $1.key }) where count > maximum {
            report(
                .outOfRange,
                file: file,
                at: root.appending(key),
                "The app has at most \(maximum) \(key); it has \(count)."
            )
        }

        for name in app.links.keys.sorted() {
            guard let link = app.links[name] else { continue }
            let names = Self.braceNames(in: link.template)
            if Set(names).count != names.count || Set(names) != Set(link.parameters.keys.map(\.rawValue)) {
                report(
                    .parameterMismatch,
                    file: file,
                    at: root.appending("links").appending(name.rawValue),
                    "Each {name} in the address is one of the link's params, once, and each param appears in it."
                )
            }
        }

        for (index, deepLink) in app.deepLinks.enumerated() {
            checkDeepLink(deepLink, file: file, at: root.appending("deepLinks").appending(index))
        }

        if let settings = app.settings {
            if project.settings?.value.id != settings {
                report(
                    .unknownSettings,
                    file: file,
                    at: root.appending("settings"),
                    "No settings file is named \(settings).namus.json."
                )
            }
        } else if let settings = project.settings {
            report(
                .unexpectedFile,
                .warning,
                file: settings.path,
                at: .root,
                "The manifest names no settings file, so this one is never read. Name it in the manifest's settings."
            )
        }
    }

    mutating func checkScreenExists(_ id: Identifier, file: String, at pointer: JSONPointer) {
        guard project.screens[id] == nil, vocabulary.nativeScreens[id] == nil else { return }
        report(.unknownScreen, file: file, at: pointer, "No screen in screens/ and no native screen is named \(id).")
    }

    /// The parameters of a screen or a native screen, by name, with whether each takes a sensitive value; nil when
    /// there's no such screen.
    func parameters(ofScreen id: Identifier) -> [Identifier: (type: ValueType, acceptsSensitive: Bool)]? {
        if let screen = project.screens[id] {
            return screen.value.parameters.mapValues { ($0, true) }
        }
        if let native = vocabulary.nativeScreens[id] {
            return Dictionary(uniqueKeysWithValues: native.parameters.map { ($0.name, ($0.type, $0.isSensitive)) })
        }
        return nil
    }

    private mutating func checkDeepLink(_ deepLink: AppManifest.DeepLink, file: String, at pointer: JSONPointer) {
        guard let parameters = parameters(ofScreen: deepLink.screen) else {
            return checkScreenExists(deepLink.screen, file: file, at: pointer.appending("screen"))
        }
        let names = deepLink.parameterNames
        let covered = Set(names)
        let isValid = names.allSatisfy { name in
            Identifier(rawValue: name).flatMap { parameters[$0] }.map { Self.isScalar($0.type) } ?? false
        }
        let required = parameters.filter { !$0.value.type.isOptional }.keys.map(\.rawValue)
        if !isValid || covered.count != names.count || !Set(required).isSubset(of: covered) {
            report(
                .deepLinkParameters,
                file: file,
                at: pointer.appending("pattern"),
                """
                Each {name} in the pattern is one of the screen's parameters of a plain type, once, and every \
                required parameter is in it.
                """
            )
        }
        if let confirmation = deepLink.confirmation {
            checkWords(confirmation, in: appContext, file: file, at: pointer.appending("confirm"))
        }
    }

    /// The names in braces in a link's address or a deep link's pattern, in order.
    static func braceNames(in text: String) -> [String] {
        text.split(separator: "{").dropFirst().compactMap { part in
            part.firstIndex(of: "}").map { String(part[..<$0]) }
        }
    }

    /// Whether a value of `type` can be written as one path segment, query value or URL part.
    static func isScalar(_ type: ValueType) -> Bool {
        switch type.unwrapped {
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .deliveryStatus, .named: true
        default: false
        }
    }

    // MARK: State

    mutating func checkStateDeclaration(
        _ declaration: StateDeclaration,
        scope: StatePath.Scope,
        file: String,
        at pointer: JSONPointer
    ) {
        guard checkDeclaredType(declaration.type, file: file, at: pointer.appending("type")) else { return }
        let initial = checkLiteral(
            declaration.initial,
            fits: declaration.type,
            file: file,
            at: pointer.appending("initial")
        )
        if let range = declaration.range {
            switch declaration.type.unwrapped {
            case .integer, .number, .decimal:
                if let number = initial.flatMap(Self.number(of:)), !range.contains(number) {
                    report(
                        .valueOutOfRange,
                        file: file,
                        at: pointer.appending("initial"),
                        "The initial value is outside the declared range."
                    )
                }
            default:
                report(.invalidFormat, file: file, at: pointer.appending("range"), "Only a number has a range.")
            }
        }
        if let maximumLength = declaration.maximumLength {
            switch declaration.type.unwrapped {
            case .string, .id:
                if case .string(let text)? = initial, text.unicodeScalars.count > maximumLength {
                    report(
                        .valueOutOfRange,
                        file: file,
                        at: pointer.appending("initial"),
                        "The initial text is longer than the declared maxLength."
                    )
                }
            default:
                report(.invalidFormat, file: file, at: pointer.appending("maxLength"), "Only text has a maxLength.")
            }
        }
        if declaration.isSensitive && declaration.isPersisted {
            report(
                .sensitivePersisted,
                file: file,
                at: pointer,
                """
                Sensitive state is never kept between runs. Remove persist, or sensitive if the value holds no \
                personal data.
                """
            )
        }
        if declaration.isPersisted && scope == .screen {
            report(
                .notOneOf,
                file: file,
                at: pointer.appending("persist"),
                "Only the app's state is kept between runs; a screen's lives while the screen does."
            )
        }
    }

    /// A number's value as a double, for checking bounds.
    static func number(of value: Value) -> Double? {
        switch value {
        case .integer(let integer): Double(integer)
        case .number(let number): number
        case .decimal(let decimal): NSDecimalNumber(decimal: decimal).doubleValue
        default: nil
        }
    }

    // MARK: Settings

    mutating func checkSettings() {
        guard let located = project.settings else { return }
        let settings = located.value
        let file = located.path
        for key in settings.values.keys.sorted() {
            guard let setting = settings.values[key] else { continue }
            let pointer = JSONPointer.root.appending("values").appending(key.rawValue)
            let value = checkLiteral(
                setting.defaultValue,
                fits: setting.kind.valueType,
                file: file,
                at: pointer.appending("default")
            )
            if let range = setting.range {
                if setting.kind == .integer || setting.kind == .number {
                    if let number = value.flatMap(Self.number(of:)), !range.contains(number) {
                        report(
                            .valueOutOfRange,
                            file: file,
                            at: pointer.appending("default"),
                            "The default is outside the setting's range."
                        )
                    }
                } else {
                    report(
                        .invalidFormat,
                        file: file,
                        at: pointer.appending("range"),
                        "Only a number setting has a range."
                    )
                }
            }
            if !setting.choices.isEmpty || setting.maximumLength != nil {
                if setting.kind == .string, case .string(let text)? = value {
                    if !setting.choices.isEmpty, !setting.choices.contains(where: { $0.rawValue == text }) {
                        report(
                            .valueOutOfRange,
                            file: file,
                            at: pointer.appending("default"),
                            "The default is one of the setting's choices."
                        )
                    }
                    if let maximum = setting.maximumLength, text.unicodeScalars.count > maximum {
                        report(
                            .valueOutOfRange,
                            file: file,
                            at: pointer.appending("default"),
                            "The default is longer than the setting's maxLength."
                        )
                    }
                } else if setting.kind != .string {
                    report(.invalidFormat, file: file, at: pointer, "Only a string setting has choices or a maxLength.")
                }
            }
            if setting.isRemote { remoteSettings.insert(key) }
        }
        if remoteSettings.count > limits.remoteSettingsKeys {
            report(
                .outOfRange,
                file: file,
                at: JSONPointer.root.appending("values"),
                "At most \(limits.remoteSettingsKeys) settings may be changed remotely."
            )
        }
        guard let remote = settings.remote else {
            if !remoteSettings.isEmpty {
                report(
                    .missingKey,
                    file: file,
                    at: .root,
                    "A setting marked remote needs the file's remote: the endpoint and the key that signs its values."
                )
            }
            return
        }
        let pointer = JSONPointer.root.appending("remote")
        if let endpoint = endpoint(named: remote.endpoint) {
            if endpoint.method != .get {
                report(
                    .invalidSettingsEndpoint,
                    file: file,
                    at: pointer.appending("endpoint"),
                    "Remote settings are read with GET."
                )
            }
        } else {
            report(
                .unknownEndpoint,
                file: file,
                at: pointer.appending("endpoint"),
                "No data file has the endpoint \(remote.endpoint)."
            )
        }
        if Self.verifyingKey(remote.signedBy) == nil {
            report(
                .invalidFormat,
                file: file,
                at: pointer.appending("signedBy"),
                "The key isn't an Ed25519 public key: 32 bytes in 43 characters of base64url."
            )
        }
    }

    /// The Ed25519 public key a settings file names, or nil when the text isn't one.
    static func verifyingKey(_ text: String) -> Curve25519.Signing.PublicKey? {
        guard let bytes = try? Base64URL.decode(text), bytes.count == 32 else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: bytes)
    }

    // MARK: Data files

    mutating func checkDataFiles() {
        var endpointCount = 0
        var usedBundled: Set<String> = []
        for id in project.dataFiles.keys.sorted() {
            guard let located = project.dataFiles[id] else { continue }
            let data = located.value
            let file = located.path
            endpointCount += data.endpoints.count
            for name in data.endpoints.keys.sorted() {
                guard let endpoint = data.endpoints[name] else { continue }
                checkEndpoint(
                    endpoint,
                    file: file,
                    at: JSONPointer.root.appending("endpoints").appending(name.rawValue)
                )
            }
            for name in data.sources.keys.sorted() {
                guard let source = data.sources[name] else { continue }
                let pointer = JSONPointer.root.appending("sources").appending(name.rawValue)
                if case .bundled(let bundled, _) = source.origin { usedBundled.insert(bundled) }
                checkSource(source, in: data, file: file, at: pointer)
            }
        }
        if endpointCount > limits.endpoints {
            report(
                .outOfRange,
                file: manifest.path,
                at: .root,
                "The app's data files have at most \(limits.endpoints) endpoints; they have \(endpointCount)."
            )
        }
        for name in project.bundled.keys.sorted() where !usedBundled.contains(name) {
            report(
                .unexpectedFile,
                .warning,
                file: "data/\(name)",
                at: .root,
                "No static source names this file, so it's never read."
            )
        }
    }

    private mutating func checkEndpoint(_ endpoint: DataDefinition.Endpoint, file: String, at pointer: JSONPointer) {
        if manifest.value.backends[endpoint.backend] == nil {
            report(
                .unknownBackend,
                file: file,
                at: pointer.appending("backend"),
                "The manifest has no backend named \(endpoint.backend)."
            )
        }
        for name in endpoint.parameters.keys.sorted() {
            if let type = endpoint.parameters[name] {
                checkDeclaredType(type, file: file, at: pointer.appending("params").appending(name.rawValue))
            }
        }
        func checkPart(_ parameter: Identifier, at partPointer: JSONPointer, allowsOptional: Bool) {
            guard let type = endpoint.parameters[parameter] else {
                return report(
                    .parameterMismatch,
                    file: file,
                    at: partPointer,
                    "The endpoint has no parameter named \(parameter). Declare it in params."
                )
            }
            if !Self.isScalar(type) || (!allowsOptional && type.isOptional) {
                report(
                    .typeMismatch,
                    file: file,
                    at: partPointer,
                    "A path segment takes one plain value, never missing; a query value takes one plain value."
                )
            }
        }
        for (index, part) in endpoint.path.enumerated() {
            if case .parameter(let parameter) = part {
                checkPart(parameter, at: pointer.appending("path").appending(index), allowsOptional: false)
            }
        }
        for key in endpoint.query.keys.sorted() {
            if case .parameter(let parameter)? = endpoint.query[key] {
                checkPart(parameter, at: pointer.appending("query").appending(key), allowsOptional: true)
            }
        }
        for key in endpoint.body.keys.sorted() {
            if let parameter = endpoint.body[key], endpoint.parameters[parameter] == nil {
                report(
                    .parameterMismatch,
                    file: file,
                    at: pointer.appending("body").appending(key.rawValue),
                    "The endpoint has no parameter named \(parameter). Declare it in params."
                )
            }
        }
        checkDeclaredType(endpoint.response, file: file, at: pointer.appending("response"))
        if let maximum = endpoint.maximumResponseBytes, maximum > limits.declaredResponseBytes {
            report(
                .outOfRange,
                file: file,
                at: pointer.appending("maxResponseBytes"),
                "A response has at most \(limits.declaredResponseBytes) bytes."
            )
        }
    }

    private mutating func checkSource(
        _ source: DataDefinition.Source,
        in data: DataDefinition,
        file: String,
        at pointer: JSONPointer
    ) {
        switch source.origin {
        case .endpoint(let name):
            if let endpoint = data.endpoints[name] {
                if endpoint.method != .get {
                    report(
                        .notOneOf,
                        file: file,
                        at: pointer.appending("endpoint"),
                        "A source reads with GET; send writes with api.send."
                    )
                }
            } else {
                report(
                    .unknownEndpoint,
                    file: file,
                    at: pointer.appending("endpoint"),
                    "This data file has no endpoint named \(name)."
                )
            }
        case .provider(let name):
            if let provider = vocabulary.providers[name] {
                if source.pageSize != nil && !provider.isPaged {
                    report(
                        .notOneOf,
                        file: file,
                        at: pointer.appending("pageSize"),
                        "The provider \(name) doesn't page, so it takes no pageSize."
                    )
                }
            } else {
                report(
                    .unknownProvider,
                    file: file,
                    at: pointer.appending("provider"),
                    "No kit and nothing in the app's Swift registers a provider named \(name)."
                )
            }
        case .socket(let socket):
            if manifest.value.backends[socket.backend] == nil {
                report(
                    .unknownBackend,
                    file: file,
                    at: pointer.appending("socket").appending("backend"),
                    "The manifest has no backend named \(socket.backend)."
                )
            }
            checkDeclaredType(socket.message, file: file, at: pointer.appending("socket").appending("message"))
        case .bundled(let name, let type):
            guard checkDeclaredType(type, file: file, at: pointer.appending("staticType")) else { return }
            guard let bytes = project.bundled[name] else {
                return report(
                    .unknownSource,
                    file: file,
                    at: pointer.appending("static"),
                    "There's no file data/\(name)."
                )
            }
            checkBundledContent(bytes, name: name, as: type)
        }
        if source.isSensitive, source.cache?.storage == .disk {
            report(
                .sensitivePersisted,
                file: file,
                at: pointer.appending("cache").appending("storage"),
                "A sensitive source is never cached on disk; use memory."
            )
        }
    }

    private mutating func checkBundledContent(_ bytes: Data, name: String, as type: ValueType) {
        let file = "data/\(name)"
        guard bytes.count <= limits.fileBytes else {
            return report(
                .fileTooLarge,
                file: file,
                at: .root,
                "Bundled content has at most \(limits.fileBytes) bytes."
            )
        }
        guard let json = try? JSONValue(parsing: bytes) else {
            return report(.invalidJSON, file: file, at: .root, "Bundled content is strict JSON.")
        }
        var reader = contentReader
        guard let value = reader.read(json, as: type), reader.droppedItems == 0 else {
            return report(
                .contentMismatch,
                file: file,
                at: .root,
                "The content doesn't fit its declared type \(type): every item and field fits, with no item dropped."
            )
        }
        bundledContent[name] = value
    }

    // MARK: Words

    /// Checks words: the key is in the catalog, with as many arguments as its format places, each one a value a
    /// format can show.
    mutating func checkWords(_ text: LocalizedText, in context: FormulaContext, file: String, at pointer: JSONPointer) {
        usedKeys.insert(text.key.rawValue)
        if let catalog {
            if let entry = catalog.entries[text.key.rawValue] {
                if entry.argumentCount != text.arguments.count {
                    report(
                        .argumentCountMismatch,
                        file: file,
                        at: pointer.appending("args"),
                        """
                        The words \(text.key) take \(entry.argumentCount) argument(s); \(text.arguments.count) are \
                        given.
                        """
                    )
                }
            } else {
                report(
                    .unknownStringKey,
                    file: file,
                    at: pointer.appending("string"),
                    "The String Catalog has no key \(text.key). Add it with its words in every locale."
                )
            }
        }
        for (index, argument) in text.arguments.enumerated() {
            let argumentPointer = pointer.appending("args").appending(index)
            switch argument {
            case .literal(.list), .literal(.null):
                report(
                    .typeMismatch,
                    file: file,
                    at: argumentPointer,
                    "An argument to words is one value: a number, text, a date or a price."
                )
            case .literal:
                break
            case .formula(let formula):
                guard let value = check(formula, in: context, file: file, at: argumentPointer) else { continue }
                if value.type.isOptional {
                    report(
                        .optionalNotProven,
                        file: file,
                        at: argumentPointer.appending("="),
                        "Words need every argument; this one may be missing. Check it first, or use '??'."
                    )
                } else if !Self.isShowable(value.type) {
                    report(
                        .typeMismatch,
                        file: file,
                        at: argumentPointer.appending("="),
                        "An argument to words is one value: a number, text, a date or a price, not \(value.type)."
                    )
                }
            }
        }
    }

    /// Whether a format can show a value of `type` as one argument.
    static func isShowable(_ type: CheckedType) -> Bool {
        switch type {
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .price, .integerLiteral,
             .numberLiteral, .stringLiteral, .enumeration, .any: true
        default: false
        }
    }

    mutating func chooseCatalog() {
        let name = manifest.value.strings.table + ".xcstrings"
        for path in project.catalogs.keys.sorted() {
            if path == name {
                catalog = project.catalogs[path]
                catalogPath = path
            } else {
                report(
                    .unexpectedFile,
                    .warning,
                    file: path,
                    at: .root,
                    "The manifest's strings table is \(manifest.value.strings.table), so this catalog is never read."
                )
            }
        }
    }

    mutating func checkStrings() {
        let table = manifest.value.strings
        guard let catalog, let catalogPath else {
            if !usedKeys.isEmpty {
                report(
                    .missingStringCatalog,
                    file: manifest.path,
                    at: JSONPointer.root.appending("strings").appending("table"),
                    "The project uses words but has no \(table.table).xcstrings."
                )
            }
            return
        }
        for key in usedKeys.sorted() {
            guard let entry = catalog.entries[key] else { continue }
            let missing = table.locales.filter { !entry.locales.contains($0) }
            if !missing.isEmpty {
                report(
                    .missingLocalization,
                    file: catalogPath,
                    at: JSONPointer.root.appending("strings").appending(key),
                    "The words have no translation for: \(missing.joined(separator: ", "))."
                )
            }
        }
        for key in catalog.entries.keys.sorted() where !usedKeys.contains(key) {
            report(
                .unusedString,
                .warning,
                file: catalogPath,
                at: JSONPointer.root.appending("strings").appending(key),
                "Nothing uses these words. Remove them, or use them."
            )
        }
    }

    // MARK: Capabilities

    /// Notes that a capability is used, reporting it when the manifest doesn't declare it.
    mutating func useCapability(_ name: QualifiedName, file: String, at pointer: JSONPointer) {
        usedCapabilities.insert(name)
        if !manifest.value.capabilities.contains(name) {
            report(
                .capabilityNotDeclared,
                file: file,
                at: pointer,
                """
                The manifest doesn't declare \(name). Add it to capabilities, so the app's reach is listed in one \
                place.
                """
            )
        }
    }

    mutating func checkCapabilitiesUsed() {
        for (index, name) in manifest.value.capabilities.enumerated() where !usedCapabilities.contains(name) {
            report(
                .capabilityUnused,
                .warning,
                file: manifest.path,
                at: JSONPointer.root.appending("capabilities").appending(index),
                "Nothing uses \(name). Remove it, so the app declares only what it does."
            )
        }
    }

    // MARK: Named action lists

    /// Finds, for each screen, the named lists run from an event that isn't a person's own, directly or through
    /// other lists, and reports lists that run each other in a loop with no person's action between.
    mutating func collectRuns() {
        for id in project.screens.keys.sorted() {
            guard let located = project.screens[id] else { continue }
            let screen = located.value
            var edges: [Identifier: Set<Identifier>] = [:]
            var nonUserRoots: Set<Identifier> = []
            func visit(_ actions: [Action], isUserAction: Bool, from list: Identifier?) {
                for action in actions {
                    if case .run(let target) = action.effect {
                        if let list {
                            edges[list, default: []].insert(target)
                        } else if !isUserAction {
                            nonUserRoots.insert(target)
                        }
                    }
                    for nested in [action.onSuccess, action.onFailure, action.onCompletion] {
                        visit(nested, isUserAction: isUserAction, from: list)
                    }
                }
            }
            func visit(_ node: Node) {
                let schema = vocabulary.components[node.type]
                for (event, actions) in node.events {
                    let isUserAction = schema?.events.first { $0.name == event }?.isUserAction ?? false
                    visit(actions, isUserAction: isUserAction, from: nil)
                }
                for action in node.accessibility.actions { visit(action.actions, isUserAction: true, from: nil) }
                for contained in node.containedNodes { visit(contained) }
            }
            for (event, actions) in screen.events { visit(actions, isUserAction: event.isUserAction, from: nil) }
            for alert in screen.alerts.values {
                for button in alert.buttons { visit(button.actions, isUserAction: true, from: nil) }
            }
            for (name, actions) in screen.actionLists { visit(actions, isUserAction: true, from: name) }
            for item in screen.toolbar { visit(item.item) }
            visit(screen.body)
            if let bottomBar = screen.bottomBar { visit(bottomBar) }

            var nonUser = nonUserRoots
            var frontier = Array(nonUserRoots)
            while let list = frontier.popLast() {
                for next in edges[list] ?? [] where nonUser.insert(next).inserted { frontier.append(next) }
            }
            nonUserLists[id] = nonUser

            for list in Self.cycle(in: edges) {
                report(
                    .runCycle,
                    file: located.path,
                    at: JSONPointer.root.appending("actions").appending(list.rawValue),
                    """
                    Named lists run each other in a loop with no person's action between. Break the loop, or put a \
                    button between, as an alert's Retry is.
                    """
                )
            }
        }
    }

    /// The nodes on a cycle of `edges`, each once, sorted.
    static func cycle(in edges: [Identifier: Set<Identifier>]) -> [Identifier] {
        var onCycle: Set<Identifier> = []
        for start in edges.keys {
            var stack: [Identifier] = Array(edges[start] ?? [])
            var seen: Set<Identifier> = []
            while let node = stack.popLast() {
                if node == start {
                    onCycle.insert(start)
                    break
                }
                guard seen.insert(node).inserted else { continue }
                stack += edges[node] ?? []
            }
        }
        return onCycle.sorted()
    }

    // MARK: Fragments

    /// The fragments a node inserts directly, as many times as it does.
    static func insertedFragments(in node: Node) -> [Identifier] {
        var found: [Identifier] = []
        if node.type == .fragment, case .literal(.string(let name))? = node.properties["fragment"],
           let id = Identifier(rawValue: name) {
            found.append(id)
        }
        for contained in node.containedNodes { found += insertedFragments(in: contained) }
        return found
    }

    /// Reports fragments that insert themselves, and screens whose fragments nest past the limit.
    mutating func checkFragmentGraph() {
        var edges: [Identifier: Set<Identifier>] = [:]
        for (id, fragment) in project.fragments {
            edges[id] = Set(Self.insertedFragments(in: fragment.value.body))
        }
        cyclicFragments = Set(Self.cycle(in: edges))
        for id in cyclicFragments.sorted() {
            report(
                .fragmentCycle,
                file: project.fragments[id]?.path ?? "",
                at: .root,
                "The fragment inserts itself, directly or through other fragments."
            )
        }
        var depths: [Identifier: Int] = [:]
        func depth(_ id: Identifier) -> Int {
            if let known = depths[id] { return known }
            guard !cyclicFragments.contains(id) else { return 0 }
            depths[id] = 1
            let result = 1 + (edges[id] ?? []).map(depth).max().orZero
            depths[id] = result
            return result
        }
        for id in project.screens.keys.sorted() {
            guard let located = project.screens[id] else { continue }
            let screen = located.value
            let nodes = [screen.body] + screen.toolbar.map(\.item) + (screen.bottomBar.map { [$0] } ?? [])
            let deepest = nodes.flatMap(Self.insertedFragments).map(depth).max().orZero
            if deepest > limits.fragmentDepth {
                report(
                    .fragmentTooDeep,
                    file: located.path,
                    at: .root,
                    "Fragments nest at most \(limits.fragmentDepth) deep; here they nest \(deepest)."
                )
            }
        }
    }

    // MARK: Navigation and counts

    /// The screens a screen navigates to, through its own actions and the fragments it inserts.
    private func reachedScreens(from owner: Owner) -> Set<Identifier> {
        var reached = targets[owner] ?? []
        var seen: Set<Identifier> = []
        var frontier = Array((inserts[owner] ?? [:]).keys)
        while let fragment = frontier.popLast() {
            guard seen.insert(fragment).inserted else { continue }
            reached.formUnion(targets[.fragment(fragment)] ?? [])
            frontier += (inserts[.fragment(fragment)] ?? [:]).keys
        }
        return reached
    }

    mutating func checkReachability() {
        var roots: [Identifier]
        switch manifest.value.navigation {
        case .stack(let root): roots = [root]
        case .tabs(let tabs): roots = tabs.map(\.root)
        }
        roots += manifest.value.deepLinks.map(\.screen)
        var reached: Set<Identifier> = []
        var frontier = roots
        while let screen = frontier.popLast() {
            guard reached.insert(screen).inserted else { continue }
            frontier += reachedScreens(from: .screen(screen))
        }
        let severity: Diagnostic.Severity = configuration == .release ? .error : .warning
        for id in project.screens.keys.sorted() where !reached.contains(id) {
            report(
                .unreachableScreen,
                severity,
                file: project.screens[id]?.path ?? "",
                at: .root,
                """
                No navigation, tab or deep link reaches this screen, so no one, App Review included, can see it. \
                Navigate to it, or remove it.
                """
            )
        }
    }

    mutating func countNodes() {
        var totals: [Identifier: Int] = [:]
        func total(ofFragment id: Identifier) -> Int {
            if let known = totals[id] { return known }
            guard !cyclicFragments.contains(id) else { return 0 }
            totals[id] = 0
            let inserted = (inserts[.fragment(id)] ?? [:]).reduce(0) { $0 + $1.value * total(ofFragment: $1.key) }
            let result = (ownNodes[.fragment(id)] ?? 0) + inserted
            totals[id] = result
            return result
        }
        var appTotal = 0
        for id in project.screens.keys.sorted() {
            let owner = Owner.screen(id)
            let inserted = (inserts[owner] ?? [:]).reduce(0) { $0 + $1.value * total(ofFragment: $1.key) }
            let screenTotal = (ownNodes[owner] ?? 0) + inserted
            appTotal += screenTotal
            if screenTotal > limits.nodesPerScreen {
                report(
                    .tooManyNodes,
                    file: project.screens[id]?.path ?? "",
                    at: .root,
                    """
                    A screen has at most \(limits.nodesPerScreen) nodes with its fragments inserted; this one has \
                    \(screenTotal). Use ForEach for long lists.
                    """
                )
            }
        }
        if appTotal > limits.nodesPerApp {
            report(
                .tooManyNodes,
                file: manifest.path,
                at: .root,
                "The app has at most \(limits.nodesPerApp) nodes; it has \(appTotal)."
            )
        }
        if project.screens.count > limits.screens {
            report(
                .tooManyNodes,
                file: manifest.path,
                at: .root,
                "The app has at most \(limits.screens) screens; it has \(project.screens.count)."
            )
        }
        totalNodes = appTotal
    }
}

extension Optional where Wrapped == Int {
    /// The value, or zero when there's none.
    var orZero: Int { self ?? 0 }
}
