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
            self.init(file: tree.source.path, index: node.index)
        }

        /// The ID of the node at `index` of the tree of the file at `file`.
        init(file: String, index: Int) {
            self.file = file
            self.index = index
        }
    }

    /// A name written in a string literal's interpolation, which no node of the tree holds: the file's path and the
    /// offset of the name's first byte.
    package struct TextID: Hashable, Sendable {
        /// The file's path.
        package let file: String
        /// The offset of the name's first byte in the file.
        package let offset: Int

        /// The ID of the name whose first byte is at `offset` of the file at `file`.
        package init(file: String, offset: Int) {
            self.file = file
            self.offset = offset
        }
    }

    /// The type of each type spec and each expression the check typed.
    package internal(set) var types: [NodeID: StaticType] = [:]
    /// The mark of each type spec that has one.
    package internal(set) var marks: [NodeID: Mark] = [:]
    /// What each name, path and callee the check bound resolves to (8.4): a name's node, a path's member node for
    /// what the path names, and a call's callee node.
    package internal(set) var resolutions: [NodeID: Resolution] = [:]
    /// What each name of each interpolation resolves to (8.4, 8.7.2), by where it is written: the first name, and
    /// each field after a `.`, as ``resolutions`` keeps a path's name and member nodes.
    package internal(set) var interpolations: [TextID: Resolution] = [:]
    /// The words of each string literal on its own in a text place (8.7.3), by the node that holds it: the literal
    /// expression, or the alert button whose title it is.
    package private(set) var words: [NodeID: Words] = [:]
    /// The format string of each key the words have.
    private var formats: [String: String] = [:]

    /// Keeps `words`, held by the node `id`; false when another literal derived its key from another format string,
    /// which breaks the rule of one text per key (8.7.3).
    mutating func addWords(_ words: Words, at id: NodeID) -> Bool {
        self.words[id] = words
        if let format = formats[words.key] { return format == words.format }
        formats[words.key] = words.format
        return true
    }
}
