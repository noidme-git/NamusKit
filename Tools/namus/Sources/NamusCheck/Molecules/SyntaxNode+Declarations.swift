import NamusSyntax

// Readers of a file's declarations and imports.

extension SyntaxNode {
    /// The declarations that stand directly in this node, a file, in source order.
    var declarations: [SyntaxNode] {
        nodes.filter { DeclarationKind($0.kind) != nil }
    }

    /// The imports that stand directly in this node, a file, in source order.
    var imports: [SyntaxNode] {
        nodes.filter { $0.kind == .importDeclaration }
    }

    /// The token after a declaration's head word: its name, or the string of a `package` or a `test`.
    func declaredName(in tree: SyntaxTree) -> Token? {
        var own = ownTokens[...]
        if let first = own.first, tree.text(first) == "public" { own = own.dropFirst() }
        return own.dropFirst().first
    }

    /// The `public` before a declaration's head word, when it has one.
    func publicWord(in tree: SyntaxTree) -> Token? {
        ownTokens.first.flatMap { tree.text($0) == "public" ? $0 : nil }
    }

    /// The node's span, without the line end that closes it: an import's, which ends its line.
    func spanWithoutLineEnd(in tree: SyntaxTree) -> SourceSpan {
        let tokens = tokens.filter { $0.kind != .newline && $0.kind != .endOfFile }
        guard let first = tokens.first, let last = tokens.last else { return span }
        return tree.source.span(first.range.lowerBound..<last.range.upperBound)
    }
}
