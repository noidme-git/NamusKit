import Foundation

/// One row of a settings screen: a switch, a choice, a number, text, a link, an action or a value to read.
///
/// Make one with the factory for its kind, and add it to a ``SettingsSection``:
///
/// ```swift
/// Setting.toggle("privacy.read-receipts", title: "Read receipts", default: true, keywords: ["seen", "ticks"])
/// Setting.choice("appearance.theme", title: "Theme", options: [
///     SettingOption("system", title: "Automatic"),
///     SettingOption("light", title: "Light"),
///     SettingOption("dark", title: "Dark")
/// ], default: "system")
/// Setting.number("media.quality", title: "Photo quality", in: 0.5...1, step: 0.1, default: 0.8, format: .percent)
/// Setting.text("profile.status", title: "Status", default: "", maximumLength: 140)
/// Setting.link("help.guide", title: "Help", url: helpURL)
/// Setting.action("chats.clear", title: "Clear all chats", role: .destructive) { try await chats.removeAll() }
/// Setting.info("about.version", title: "Version", value: "\(version)")
/// ```
///
/// Any kit can declare its settings, since they need nothing but this kit. NamusKitSettingsUI's settings model shows
/// them, checks each value against its setting, and stores switches, choices, numbers and text as a ``SettingValue``
/// under the ``key``; links, actions and info hold none. A setting marked ``isPrivate``, such as anything naming the
/// person's safety contacts, is never exported and its value never written to the log.
///
/// The settings model logs a change by its key. Of the values, only a switch's state is written, and only when the
/// setting isn't private: a number can be an amount, a weight or an age, so it's never written, and an option's ID,
/// which an app may build from what identifies a person or an account, is written only redacted.
public struct Setting: Identifiable, Sendable {
    /// What a setting is, and what it needs to be shown, checked and stored.
    public enum Kind: Sendable {
        /// A switch, off or on.
        case toggle(default: Bool)
        /// One of a fixed list of options, stored as the chosen option's ID.
        case choice(options: [SettingOption], default: String)
        /// A number in `range`, rounded to a multiple of `step` from its lower bound when there is one, and shown as
        /// `format` writes it, such as `80%` for 0.8 with `.percent`.
        case number(
            range: ClosedRange<Double>,
            step: Double?,
            default: Double,
            format: any FormatStyle<Double, String> & Sendable
        )
        /// One line of text, trimmed of the spaces and line breaks around it, with a space for each line break inside
        /// it; at most `maximumLength` characters long when there's a limit, and never empty unless `allowsEmpty`.
        case text(default: String, maximumLength: Int?, allowsEmpty: Bool)
        /// A link to open, such as a help page.
        case link(URL)
        /// Something to do now, such as clearing a cache, run by the settings model.
        case action(role: SettingActionRole, perform: @Sendable () async throws -> Void)
        /// A value to read, such as a version number, in the person's language. A value that changes while the app
        /// runs, such as the storage used, belongs in a row of the app's own.
        case info(LocalizedStringResource)
    }

    /// The name the setting is stored, looked up and exported under.
    public var key: SettingKey
    /// What the person reads.
    public var title: LocalizedStringResource
    /// More words under the title; none by default.
    public var subtitle: LocalizedStringResource?
    /// An SF Symbol shown beside the title; none by default.
    public var systemImage: String?
    /// Other words a person might search for, such as "dark mode" for a theme; the title is always searched.
    public var keywords: [LocalizedStringResource]
    /// What the setting is.
    public var kind: Kind
    /// When the setting is shown; always when nil.
    public var shownWhen: SettingCondition?
    /// Whether the value is the person's private business, such as who their safety contacts are: then it's never
    /// exported, and the log writes only the setting's key when it changes, never its value.
    public var isPrivate: Bool

    /// The setting's key, which identifies it.
    public var id: SettingKey { key }

    /// Creates a setting of any kind. The factory for each kind, such as
    /// ``toggle(_:title:default:subtitle:systemImage:keywords:shownWhen:isPrivate:)``, reads better.
    public init(
        _ key: SettingKey,
        title: LocalizedStringResource,
        kind: Kind,
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil,
        isPrivate: Bool = false
    ) {
        self.key = key
        self.title = title
        self.kind = kind
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.keywords = keywords
        self.shownWhen = shownWhen
        self.isPrivate = isPrivate
    }

    /// The value the setting holds until the person changes it, or after a reset; nil for links, actions and info,
    /// which hold none.
    public var defaultValue: SettingValue? {
        switch kind {
        case .toggle(let value): .bool(value)
        case .choice(_, let value): .text(value)
        case .number(_, _, let value, _): .number(value)
        case .text(let value, _, _): .text(value)
        case .link, .action, .info: nil
        }
    }

    /// Whether the setting holds a value the settings model stores: true for switches, choices, numbers and text.
    public var holdsValue: Bool { defaultValue != nil }
}

/// What running a setting's action does, so a screen can style it and ask first when it can't be undone.
public enum SettingActionRole: Hashable, Sendable {
    /// An action that's safe to run.
    case standard
    /// An action that removes something or can't be undone, such as clearing a cache or signing out.
    case destructive
}
