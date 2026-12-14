import NamusSyntax

/// What the check found out about a project's source, kept so lowering (chapter 9) reads it without checking
/// again: the type of each type spec and expression, what each name resolves to, and each mark.
package struct CheckedModel: Sendable {
    /// A node of a source file: the file's path and the node's index in its tree.
    package struct NodeID: Hashable, Sendable {
        /// The file's path.
        package let file: String
        /// The node's index in the file's tree.
        package let index: Int

        /// The ID of `node`, in `tree`.
        init(_ node: SyntaxNode, in tree: SyntaxTree) {
            file = tree.source.path
            index = node.index
        }
    }

    /// The type of each type spec and each expression the check typed.
    package internal(set) var types: [NodeID: StaticType] = [:]
    /// The mark of each type spec that has one.
    package internal(set) var marks: [NodeID: Mark] = [:]
    /// What each name and path the check bound resolves to (8.4).
    package internal(set) var resolutions: [NodeID: Resolution] = [:]
}
