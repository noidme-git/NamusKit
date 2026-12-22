/// Component tokens behind one reference, so a theme, a resolved theme and the environment that carry them copy a
/// pointer rather than every component's tokens. They never change: a change makes new ones.
final class SharedComponents: Sendable, Equatable {
    /// No overrides: every component keeps the theme's own look.
    static let none = SharedComponents(Theme.Components())

    /// The tokens.
    let components: Theme.Components

    /// Keeps `components`.
    init(_ components: Theme.Components) {
        self.components = components
    }

    /// These tokens with `overrides` over them, value by value, merged once here: these same ones where `overrides`
    /// is ``none``.
    func overridden(by overrides: SharedComponents) -> SharedComponents {
        overrides === Self.none ? self : SharedComponents(components.overridden(by: overrides.components))
    }

    /// Whether both hold the same tokens; at once when they're the same ones.
    static func == (lhs: SharedComponents, rhs: SharedComponents) -> Bool {
        lhs === rhs || lhs.components == rhs.components
    }
}
