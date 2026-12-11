/// A writable piece of state: `screen.` or `app.` and the key it's declared under, such as `screen.quantity`.
///
/// Only actions and bindings write state, and only through a state path. The other scopes formulas read (`params`,
/// `data`, `settings`, `env`) have no state path, so nothing can write them.
public struct StatePath: Hashable, Sendable, CustomStringConvertible {
    /// Where a piece of state lives.
    public enum Scope: String, Hashable, Sendable, CaseIterable {
        /// State declared in the app manifest: it lives as long as the app runs, and may be kept between runs.
        case app
        /// State declared in a screen: it lives as long as that screen is on the navigation stack.
        case screen
    }

    /// Where the state lives.
    public let scope: Scope
    /// The key the state is declared under.
    public let key: Identifier

    /// The path to the state declared under `key` in `scope`.
    public init(scope: Scope, key: Identifier) {
        self.scope = scope
        self.key = key
    }

    /// The path written as text, such as `screen.quantity`, or nil when the text isn't a scope and an identifier.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let scope = Scope(rawValue: String(parts[0])),
              let key = Identifier(rawValue: String(parts[1])) else { return nil }
        self.init(scope: scope, key: key)
    }

    /// The path as text, such as `screen.quantity`.
    public var description: String { "\(scope.rawValue).\(key.rawValue)" }

    /// The JSON Schema pattern of the grammar.
    static let pattern = "^(screen|app)\\.[a-z][A-Za-z0-9]{0,47}$"
}
