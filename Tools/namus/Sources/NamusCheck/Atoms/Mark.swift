import NamusSyntax

/// The mark a type spec gives a value (spec 8.6): whether it may hold personal data.
package enum Mark: Hashable, Sendable {
    /// `plain`: the value holds no personal data.
    case plain
    /// `sensitive`: the value may hold personal data.
    case sensitive
}

extension Mark {
    /// The mark that ends the type spec `spec` (5.5), when it has one.
    init?(of spec: SyntaxNode, in tree: SyntaxTree) {
        switch spec.ownTokens.last.map(tree.text) {
        case "plain": self = .plain
        case "sensitive": self = .sensitive
        default: return nil
        }
    }
}
