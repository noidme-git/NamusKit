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

    /// Where an endpoint's data comes from (8.8.5): the first property of its block that ``EndpointKind`` names,
    /// or nil when it gives none.
    func endpointKind(in tree: SyntaxTree) -> EndpointKind? {
        let properties = node(.propertyBlock)?.nodes.filter { $0.kind == .property } ?? []
        return properties.lazy.compactMap { $0.tokens.first.map(tree.text).flatMap(EndpointKind.init) }.first
    }

    /// The names of this node, a qualified name such as `share.show`, joined by `.`.
    func qualifiedName(in tree: SyntaxTree) -> String {
        tokens.filter { $0.kind == .name }.map(tree.text).joined(separator: ".")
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
