import Foundation
import NamusKitWire

extension Linker {
    // MARK: The manifest

    mutating func checkManifest() {
        checkRendererAndThemes()
        checkNavigation()
        checkStateAndCapabilities()
        checkCountsAndLinks()
        checkDeepLinksAndSettings()
    }

    /// The renderer the app needs, its themes, and screen names a native screen also takes.
    private mutating func checkRendererAndThemes() {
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
                "No theme in themes/ is named \(app.themes.defaultTheme).",
                naming: app.themes.defaultTheme.rawValue,
                among: project.themes.keys.map(\.rawValue)
            )
        }
        for (index, choice) in app.themes.choices.enumerated() where project.themes[choice] == nil {
            report(
                .unknownTheme,
                file: file,
                at: root.appending("theme").appending("choices").appending(index),
                "No theme in themes/ is named \(choice).",
                naming: choice.rawValue,
                among: project.themes.keys.map(\.rawValue)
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
    }

    /// The navigation stack's root, or each tab.
    private mutating func checkNavigation() {
        let file = manifest.path
        let root = JSONPointer.root
        switch manifest.value.navigation {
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
    }

    /// The app's state and the capabilities it uses.
    private mutating func checkStateAndCapabilities() {
        let app = manifest.value
        let file = manifest.path
        let root = JSONPointer.root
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

        for (index, name) in app.capabilities.enumerated() where !Capability.builtInNames.contains(name) {
            let pointer = root.appending("capabilities").appending(index)
            if !Action.isCapabilityName(name.rawValue) {
                report(.reservedName, file: file, at: pointer, Self.reservedCapabilityMessage(name))
            } else if vocabulary.capabilities[name] == nil {
                report(
                    .capabilityNotRegistered,
                    file: file,
                    at: pointer,
                    """
                    No kit and nothing in the app's Swift registers \(name), so the app can't use it. Register it, or \
                    remove it.
                    """,
                    naming: name.rawValue,
                    among: vocabulary.capabilities.keys.map(\.rawValue) + Capability.builtInNames.map(\.rawValue)
                )
            }
        }
    }

    /// Why the manifest can't declare `name`, a name the language keeps for its own actions: one of those actions,
    /// which needs no declaration, or a name in their areas, where no capability is ever registered.
    private static func reservedCapabilityMessage(_ name: QualifiedName) -> String {
        if Action.builtInNames.contains(name.rawValue) {
            return """
                \(name) is one of the language's own actions, not a capability, so the app doesn't declare it. \
                Remove it.
                """
        }
        let areas = Action.builtInAreas.sorted().joined(separator: ", ")
        return """
            \(name) is in an area of the language's own actions (\(areas)), where no capability is registered. Remove \
            it, or declare the capability under its kit's own area.
            """
    }

    /// The limits on backends, image hosts, links and deep links, and each link's address.
    private mutating func checkCountsAndLinks() {
        let app = manifest.value
        let file = manifest.path
        let root = JSONPointer.root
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
    }

    /// Each deep link, and the settings file the manifest names.
    private mutating func checkDeepLinksAndSettings() {
        let app = manifest.value
        let file = manifest.path
        let root = JSONPointer.root
        for (index, deepLink) in app.deepLinks.enumerated() {
            checkDeepLink(deepLink, file: file, at: root.appending("deepLinks").appending(index))
        }

        if let settings = app.settings {
            if project.settings?.value.id != settings {
                report(
                    .unknownSettings,
                    file: file,
                    at: root.appending("settings"),
                    "No settings file is named \(settings)\(FileFormat.fileSuffix)."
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
        report(
            .unknownScreen,
            file: file,
            at: pointer,
            "No screen in screens/ and no native screen is named \(id).",
            naming: id.rawValue,
            among: project.screens.keys.map(\.rawValue) + vocabulary.nativeScreens.keys.map(\.rawValue)
        )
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
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .named: true
        default: false
        }
    }

    // MARK: State

    /// The most characters text in state of `declaration` holds: its declared `maxLength`, or the limits' bound for
    /// state, as the app holds it at run time.
    func maximumLength(of declaration: StateDeclaration) -> Int {
        declaration.maximumLength ?? limits.stateStringLength
    }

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
        switch declaration.type.unwrapped {
        case .string, .id:
            if case .string(let text)? = initial, text.unicodeScalars.count > maximumLength(of: declaration) {
                report(
                    .valueOutOfRange,
                    file: file,
                    at: pointer.appending("initial"),
                    declaration.maximumLength == nil
                        ? "The initial text is longer than state holds: at most \(limits.stateStringLength) characters."
                        : "The initial text is longer than the declared maxLength."
                )
            }
        default:
            if declaration.maximumLength != nil {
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
}

extension Optional where Wrapped == Int {
    /// The value, or zero when there's none.
    var orZero: Int { self ?? 0 }
}
