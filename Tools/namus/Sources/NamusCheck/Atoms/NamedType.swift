/// What a TypeName names (spec 8.4.1, 8.9.1), as a name the check meets in an expression or a callee.
enum NamedType: Hashable, Sendable {
    /// A screen of the project.
    case screen(String)
    /// A native screen of the vocabulary, by the TypeName it is called by.
    case nativeScreen(String)
    /// A component of the project.
    case component(String)
    /// An atom of the vocabulary.
    case atom(String)
    /// A record or an enumeration type, of the project or of the vocabulary.
    case type(String)

    /// What it names, as a message says it.
    var kind: String {
        switch self {
        case .screen: "a screen"
        case .nativeScreen: "a native screen"
        case .component: "a component"
        case .atom: "an atom"
        case .type: "a type"
        }
    }

    /// Whether it names a screen of the project or a native screen.
    var isScreen: Bool {
        switch self {
        case .screen, .nativeScreen: true
        case .component, .atom, .type: false
        }
    }
}
