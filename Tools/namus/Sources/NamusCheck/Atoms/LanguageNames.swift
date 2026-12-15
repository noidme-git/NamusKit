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
