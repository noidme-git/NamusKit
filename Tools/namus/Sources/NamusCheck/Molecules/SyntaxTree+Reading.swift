import NamusSyntax

// Small readers of a syntax tree the check walks: the nodes under a node, and a token's text.

extension SyntaxNode {
    /// The nodes that stand directly in this one, in source order.
    var nodes: [SyntaxNode] {
        children.compactMap { element in
            if case .node(let node) = element { node } else { nil }
        }
    }

    /// The tokens that stand directly in this node, in source order, without those of the nodes under it.
    var ownTokens: [Token] {
        children.compactMap { element in
            if case .token(let token) = element { token } else { nil }
        }
    }

    /// The first node of `kind` that stands directly in this one.
    func node(_ kind: SyntaxKind) -> SyntaxNode? {
        nodes.first { $0.kind == kind }
    }
}

extension SyntaxTree {
    /// The bytes of `token`, as text.
    func text(_ token: Token) -> String {
        String(decoding: source.bytes[token.range], as: UTF8.self)
    }

    /// The span of `token`.
    func span(_ token: Token) -> SourceSpan {
        source.span(token.range)
    }
}
