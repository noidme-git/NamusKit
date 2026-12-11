/// A screen, `screens/<id>.namus.json`: its parameters, state, data, actions, alerts and node tree.
public struct ScreenDefinition: Hashable, Sendable {
    /// How the navigation bar shows the title.
    public enum TitleDisplay: String, Hashable, Sendable, CaseIterable {
        /// Small, in the bar.
        case inline
        /// Large, under the bar until the content scrolls.
        case large
    }

    /// An event of the screen itself.
    public enum Event: String, Hashable, Sendable, CaseIterable {
        /// The screen appeared. Not a person's action.
        case appear
        /// The screen disappeared. Not a person's action.
        case disappear
        /// The person pulled to refresh.
        case refresh

        /// Whether the event is the person's own action, which capabilities that need one accept.
        public var isUserAction: Bool { self == .refresh }
    }

    /// Where a toolbar item sits, as SwiftUI places it.
    public enum ToolbarPlacement: String, Hashable, Sendable, CaseIterable {
        /// The main action.
        case primaryAction
        /// A secondary action.
        case secondaryAction
        /// The action that cancels.
        case cancellationAction
        /// The action that confirms.
        case confirmationAction
        /// The middle of the bar.
        case principal
    }

    /// One of the screen's data sources, with its arguments.
    public struct DataRequest: Hashable, Sendable {
        /// The source, as `<data file>.<source>`.
        public let source: QualifiedName
        /// The source's parameters.
        public let arguments: [Identifier: ArgumentValue]
    }

    /// An alert or confirmation dialog the screen may show with `alert.show`.
    public struct Alert: Hashable, Sendable {
        /// The title.
        public let title: PropertyValue
        /// The message; nil for none.
        public let message: PropertyValue?
        /// How it's shown.
        public let style: Style
        /// The options, each drawn as one of its buttons: one to four.
        public let options: [Option]
    }

    /// One item of the navigation bar.
    public struct ToolbarEntry: Hashable, Sendable {
        /// Where it sits.
        public let placement: ToolbarPlacement
        /// What it shows.
        public let item: Node
    }

    /// The system search field on the screen.
    public struct Search: Hashable, Sendable {
        /// The state the search text is kept in.
        public let text: StatePath
        /// The prompt shown in the empty field.
        public let prompt: LocalizedText
    }

    /// The format the screen is written in.
    public let version: FormatVersion
    /// The screen's identifier, its file name.
    public let id: Identifier
    /// The title: words, untranslated words, or a formula; nil for none.
    public let title: PropertyValue?
    /// How the title shows; nil for the system's choice.
    public let titleDisplay: TitleDisplay?
    /// The parameters navigation passes, by name.
    public let parameters: [Identifier: ValueType]
    /// The screen's state, by key.
    public let state: [Identifier: StateDeclaration]
    /// The screen's data sources, by the name formulas read them under (`data.<name>`).
    public let data: [Identifier: DataRequest]
    /// Named action lists, for `run`.
    public let actionLists: [Identifier: [Action]]
    /// Alerts, for `alert.show`.
    public let alerts: [Identifier: Alert]
    /// The navigation bar's items.
    public let toolbar: [ToolbarEntry]
    /// The search field; nil for none.
    public let search: Search?
    /// The action lists the screen's own events run.
    public let events: [Event: [Action]]
    /// The screen's content.
    public let body: Node
    /// What's drawn in the bar at the bottom; nil for none.
    public let bottomBar: Node?
    /// Per-component token overrides for the whole screen.
    public let componentTokens: [Identifier: [Identifier: Literal]]
}

/// A fragment, `fragments/<id>.namus.json`: a node tree with typed parameters that screens insert with a `Fragment`
/// node. It has no state, data, alerts or toolbar of its own.
public struct FragmentDefinition: Hashable, Sendable {
    /// The format the fragment is written in.
    public let version: FormatVersion
    /// The fragment's identifier, its file name.
    public let id: Identifier
    /// The parameters a `Fragment` node passes, by name; the tree reads them as `params.<name>`.
    public let parameters: [Identifier: ValueType]
    /// The tree inserted.
    public let body: Node
}

extension ScreenDefinition.Alert {
    /// How it's shown.
    public enum Style: String, Hashable, Sendable, CaseIterable {
        /// An alert.
        case alert
        /// A confirmation dialog.
        case confirmationDialog
    }

    /// The role a button has.
    public enum Role: String, Hashable, Sendable, CaseIterable {
        /// It cancels.
        case cancel
        /// It destroys something.
        case destructive
    }

    /// One choice an alert offers, drawn as one of its buttons.
    public struct Option: Hashable, Sendable {
        /// The button's title.
        public let title: LocalizedText
        /// Its role; nil for none.
        public let role: Role?
        /// What it runs: a person's action.
        public let actions: [Action]
    }
}
