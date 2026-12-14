import NamusSyntax

/// The properties a declaration or an entry gives (spec 8.8): the first one of each name, in the order written. A
/// second one of a name is N1104, reported where the properties are read.
struct GivenProperties: Sendable {
    /// One property: its name and its node.
    struct Given: Sendable {
        /// The property's name.
        let name: String
        /// The property's node: its name, `:` and its value.
        let node: SyntaxNode
    }

    /// The properties, in the order written.
    private(set) var all: [Given] = []

    /// The property named `name`, if it is given.
    func node(_ name: String) -> SyntaxNode? {
        all.first { $0.name == name }?.node
    }

    /// The value of the property named `name`, if it is given.
    func value(_ name: String) -> SyntaxNode? {
        node(name)?.nodes.last
    }

    /// Adds the property `name`, unless one of that name is given already; says whether it was added.
    mutating func add(_ name: String, _ node: SyntaxNode) -> Bool {
        guard self.node(name) == nil else { return false }
        all.append(Given(name: name, node: node))
        return true
    }
}
