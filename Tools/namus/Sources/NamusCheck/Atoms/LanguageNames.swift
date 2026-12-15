/// A root of the language (spec 8.4.1): a name visible everywhere, whose paths read the app's state, the settings
/// file's values and the environment (8.4.2).
enum Root: String, CaseIterable, Sendable {
    /// `app`: the manifest's states.
    case app
    /// `settings`: the values of the settings file.
    case settings
    /// `env`: the values of the 0.1 `env`.
    case env

    /// Every root's name.
    static let names = Set(allCases.map(\.rawValue))
}

/// An effect area of the language (spec 8.4.1, 8.11.2): a name visible everywhere, whose effects are called only in
/// an action.
enum EffectArea: String, CaseIterable, Sendable {
    /// `alert`.
    case alert
    /// `data`.
    case data
    /// `link`.
    case link
    /// `navigate`.
    case navigate
    /// `permission`.
    case permission
    /// `share`.
    case share
    /// `state`.
    case state
    /// `theme`.
    case theme

    /// Every effect area's name.
    static let names = Set(allCases.map(\.rawValue))
}
