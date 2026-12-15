import NamusSyntax

/// What a string literal names where 8.4.3 takes "a name given by a string": a theme, a data provider or the
/// settings file. Each says the code for a name nothing has there, its rule, and whether it has candidates.
enum StringName: Hashable, Sendable {
    /// A theme file, by its id: the manifest's `theme` and each of its `themeChoices` (8.8.1).
    case theme
    /// A theme the manifest's `themeChoices` offers: the argument of `theme.choose` (8.11.2).
    case themeChoice
    /// A data provider of the vocabulary: an endpoint's `provider` (8.8.5).
    case provider
    /// The settings file, by its id: the manifest's `settings` (8.8.1).
    case settingsFile

    /// The code for a name nothing has there (8.4.3).
    var code: DiagnosticCode {
        switch self {
        case .theme, .themeChoice: .unknownTheme
        case .provider: .unknownProvider
        case .settingsFile: .unknownSettings
        }
    }

    /// The section whose rule takes the name.
    var rule: String {
        switch self {
        case .theme, .settingsFile: "8.8.1"
        case .themeChoice: "8.11.2"
        case .provider: "8.8.5"
        }
    }

    /// Where the names are, for a message: "Nothing is named `x` …".
    var place: String {
        switch self {
        case .theme: "among the theme files"
        case .themeChoice: "among the manifest's `themeChoices`"
        case .provider: "among the data providers"
        case .settingsFile: "among the settings files at the project's top"
        }
    }

    /// Whether the names are the diagnostic's candidates: the settings file has none (8.4.3).
    var hasCandidates: Bool { self != .settingsFile }
}
