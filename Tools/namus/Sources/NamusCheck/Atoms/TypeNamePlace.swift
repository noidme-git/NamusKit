import NamusSyntax

/// A place where a TypeName call stands, by the table of spec 8.9.1: which kinds of TypeName it takes, and the code
/// of a name nothing declares there (8.4.3). A TypeName call anywhere else, a property whose table names a built-in
/// record aside, is N1107, which the check of expressions reports (8.5.6).
enum TypeNamePlace: Hashable, Sendable {
    /// A view statement, which draws an atom or a component (8.10).
    case view
    /// The argument of the `fallback` modifier, which draws an atom or a component instead (8.9.3).
    case fallback
    /// The argument of `navigate.push` or `navigate.present`: the screen or the native screen to show (8.11.2).
    case navigation
    /// The manifest's or a tab's `root`: the first screen (8.8.1).
    case root
    /// A deep link's `screen`: the screen the link opens (8.8.1).
    case deepLink

    /// Whether the place takes a TypeName that names `named`: the kinds of its row.
    func takes(_ named: NamedType) -> Bool {
        switch (self, named) {
        case (.view, .atom), (.view, .component), (.fallback, .atom), (.fallback, .component),
             (.navigation, .screen), (.navigation, .nativeScreen), (.root, .screen), (.deepLink, .screen):
            true
        default:
            false
        }
    }

    /// Whether the place takes a screen rather than a view to draw, which decides the code of a name nothing
    /// declares there and its candidates (8.4.3).
    var takesAScreen: Bool {
        switch self {
        case .view, .fallback: false
        case .navigation, .root, .deepLink: true
        }
    }

    /// The code of a name nothing declares there (8.4.3): N0311 in a view call, N0301 where a screen is taken.
    var unknownCode: DiagnosticCode { takesAScreen ? .unknownScreen : .unknownComponent }

    /// What the place takes, as a message says it.
    var taken: String {
        switch self {
        case .view: "a view statement draws an atom or a component"
        case .fallback: "`fallback` draws an atom or a component"
        case .navigation: "`navigate.push` and `navigate.present` show a screen or a native screen"
        case .root: "a root is a screen of the project"
        case .deepLink: "a deep link opens a screen of the project"
        }
    }
}
