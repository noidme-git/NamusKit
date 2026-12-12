/// One step of an action list: what it does, when, and what runs after it.
///
/// Written as `{"do": "state.set", "path": "screen.quantity", "value": 1}`. The `do` key names the effect, and each
/// effect has its own fixed keys, so an action can't carry a key its effect doesn't read. Effects that reach outside
/// the app are capabilities, which the manifest declares and a kit registers.
public struct Action: Hashable, Sendable {
    /// What an action does.
    public enum Effect: Hashable, Sendable {
        /// `state.set`: writes a checked value to state.
        case setState(StatePath, ArgumentValue)
        /// `state.reset`: puts state back to its initial value.
        case resetState(StatePath)
        /// `navigate.push`: pushes a screen with its parameters.
        case push(screen: Identifier, arguments: [Identifier: ArgumentValue])
        /// `navigate.present`: presents a screen with its parameters, as a sheet or over the full screen.
        case present(screen: Identifier, arguments: [Identifier: ArgumentValue], style: PresentationStyle)
        /// `navigate.back`: pops the top screen.
        case back
        /// `navigate.dismiss`: dismisses the presented screen.
        case dismiss
        /// `navigate.tab`: selects a tab.
        case selectTab(Identifier)
        /// `alert.show`: shows one of the screen's alerts.
        case showAlert(Identifier)
        /// `data.reload`: reloads one of the screen's data sources.
        case reload(source: Identifier)
        /// `data.loadMore`: loads the next page of one of the screen's data sources.
        case loadMore(source: Identifier)
        /// `theme.choose`: switches to one of the manifest's theme choices.
        case chooseTheme(Identifier)
        /// `run`: runs one of the screen's named action lists.
        case run(Identifier)
        /// `api.send`: calls a declared endpoint with its parameters.
        case send(endpoint: QualifiedName, arguments: [Identifier: ArgumentValue])
        /// `link.open`: opens a declared link with its parameters, once the person confirms.
        case openLink(Identifier, arguments: [Identifier: ArgumentValue])
        /// `share.show`: offers words, content or a declared link to the system share sheet.
        case share(ShareContent)
        /// `permission.request`: asks for a system permission through the kit that owns it.
        case requestPermission(SystemPermission)
        /// Any other capability, by name, with its arguments.
        case capability(QualifiedName, arguments: [Identifier: ArgumentValue])

        /// The `do` name the effect is written with.
        public var name: String {
            switch self {
            case .setState: "state.set"
            case .resetState: "state.reset"
            case .push: "navigate.push"
            case .present: "navigate.present"
            case .back: "navigate.back"
            case .dismiss: "navigate.dismiss"
            case .selectTab: "navigate.tab"
            case .showAlert: "alert.show"
            case .reload: "data.reload"
            case .loadMore: "data.loadMore"
            case .chooseTheme: "theme.choose"
            case .run: "run"
            case .send: "api.send"
            case .openLink: "link.open"
            case .share: "share.show"
            case .requestPermission: "permission.request"
            case .capability(let name, _): name.rawValue
            }
        }

        /// The capability the effect uses, which the manifest must declare; nil for effects inside the app.
        public var capability: QualifiedName? {
            switch self {
            case .send, .openLink, .share, .requestPermission: QualifiedName(rawValue: name)
            case .capability(let name, _): name
            default: nil
            }
        }
    }

    /// How a presented screen covers the one under it.
    public enum PresentationStyle: String, Hashable, Sendable, CaseIterable {
        /// A sheet over part of the screen.
        case sheet
        /// A cover over the whole screen.
        case fullScreen
    }

    /// What `share.show` offers.
    public enum ShareContent: Hashable, Sendable {
        /// Words, untranslated words, or a formula of type `string`.
        case text(PropertyValue)
        /// A declared link with its parameters.
        case link(Identifier, arguments: [Identifier: ArgumentValue])
    }

    /// What the action does.
    public let effect: Effect
    /// The action runs only while this formula is true (`if`); nil when it always runs.
    public let condition: Formula?
    /// What runs when the effect succeeds (`then`), with `result` bound to its result.
    public let onSuccess: [Action]
    /// What runs when the effect fails (`catch`), with `error.kind` bound to why.
    public let onFailure: [Action]
    /// What runs after either (`finally`).
    public let onCompletion: [Action]

    /// An action read from a definition.
    init(
        effect: Effect,
        condition: Formula? = nil,
        onSuccess: [Action] = [],
        onFailure: [Action] = [],
        onCompletion: [Action] = []
    ) {
        self.effect = effect
        self.condition = condition
        self.onSuccess = onSuccess
        self.onFailure = onFailure
        self.onCompletion = onCompletion
    }

    /// The `do` names of the effects built into the language, each with its own keys.
    static let builtInNames: Set<String> = [
        "state.set", "state.reset", "navigate.push", "navigate.present", "navigate.back", "navigate.dismiss",
        "navigate.tab", "alert.show", "data.reload", "data.loadMore", "theme.choose", "run", "api.send", "link.open",
        "share.show", "permission.request"
    ]

    /// The areas the language's own effects are named in, such as `state` and `navigate`. No capability is
    /// registered in one, so a `do` in one of them is always a built-in effect, and a misspelt one, such as
    /// `state.sett`, is reported as one rather than as a capability nothing registers.
    static let builtInAreas: Set<String> = Set(builtInNames.compactMap { name in
        let parts = name.split(separator: ".")
        return parts.count == 2 ? String(parts[0]) : nil
    })

    /// Whether a capability may be named `name`: not one of the language's own effects, nor in one of their areas.
    static func isCapabilityName(_ name: String) -> Bool {
        guard let area = name.split(separator: ".").first else { return false }
        return !builtInAreas.contains(String(area)) && !builtInNames.contains(name)
    }
}

/// A permission the system asks the person for, through the kit that owns it.
public enum SystemPermission: String, Hashable, Sendable, CaseIterable {
    /// Notifications.
    case notifications
    /// The device's location.
    case location
    /// The camera.
    case camera
    /// The microphone.
    case microphone
    /// The person's contacts.
    case contacts
    /// Bluetooth.
    case bluetooth

    /// The permissions to a person's own sources, whose readings hold personal data.
    static let readsPersonalData: Set<SystemPermission> = [.location, .camera, .microphone, .contacts]
}
