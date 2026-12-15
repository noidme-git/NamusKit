import NamusSyntax

// Text places (spec 8.7.1, 8.7.2): a string literal on its own there is words; any other expression that gives a
// constant string stands there as no translation reaches it (N0404); and an interpolation stands only in a string
// literal in a text place (N1201).

extension FileChecker {
    /// What an expression gives, as 8.7.1 counts constant strings.
    private enum Constancy {
        /// Only the values of string literals written in it, or `null` too.
        case string
        /// Only `null`.
        case null
    }

    /// N0404 at `node`, a value in a text place, when it gives a constant string and isn't a string literal on its
    /// own (8.7.1): no translation reaches it. Whether it was reported.
    mutating func reportConstantString(_ node: SyntaxNode) -> Bool {
        let inner = Self.unparenthesized(node)
        guard stringToken(inner) == nil, constancy(of: inner) == .string else { return false }
        report(.textNeedsWords, at: node.span, rule: "8.7.1", "No translation reaches a string an expression "
               + "chooses. Choose between words with `if` in the view, each a string literal on its own.")
        return true
    }

    /// N1201 at the first `{` of `value`, the value of a string literal outside a text place, when it has an
    /// interpolation (8.7.2): a string is never built from values. Whether it was reported.
    mutating func reportInterpolation(in value: StringLiteralValue) -> Bool {
        for case .interpolation(_, let range) in value.parts {
            report(.interpolationNotText, at: tree.source.span(range.lowerBound - 1..<range.lowerBound),
                   rule: "8.7.2", "Interpolation makes words, so it belongs in text. Choose between words with `if`, "
                   + "or pass the value.")
            return true
        }
        return false
    }

    /// The title of an alert button, the string literal `token`: a text place (8.7.1).
    mutating func buttonTitle(_ token: Token, in scope: LocalScope) {
        _ = string(token, expecting: .text, in: scope)
    }

    /// What `node` gives, as 8.7.1 counts it: a string literal, `null`, or a `? :` whose two branches, or a `??`
    /// whose two operands, each give a constant string or `null`, not both `null`; nil for anything else.
    private func constancy(of node: SyntaxNode) -> Constancy? {
        let node = Self.unparenthesized(node)
        if stringToken(node) != nil { return .string }
        if node.kind == .literalExpression, node.tokens.first.map(text) == "null" { return .null }
        let operands: ArraySlice<SyntaxNode>
        switch node.kind {
        case .conditionalExpression where node.nodes.count == 3:
            operands = node.nodes.dropFirst()
        case .binaryExpression where node.ownTokens.first?.kind == .punctuator(.doubleQuestionMark):
            operands = node.nodes[...]
        default:
            return nil
        }
        let given = operands.map { constancy(of: $0) }
        guard given.count == 2, !given.contains(where: { $0 == nil }) else { return nil }
        return given.allSatisfy { $0 == .null } ? .null : .string
    }

    /// `node` with the parentheses around it taken off.
    private static func unparenthesized(_ node: SyntaxNode) -> SyntaxNode {
        var node = node
        while node.kind == .parenthesizedExpression, let inner = node.nodes.first { node = inner }
        return node
    }
}
