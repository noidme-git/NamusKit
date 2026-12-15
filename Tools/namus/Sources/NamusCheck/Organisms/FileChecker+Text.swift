import NamusSyntax

// Text places (spec 8.7.1, 8.7.2): a string literal on its own there is words; any other expression that gives a
// constant string stands there as no translation reaches it (N0404); and an interpolation stands only in a string
// literal in a text place (N1201). A string that is not words reaches the IR as it is written (11.7).

extension FileChecker {
    /// What an expression gives, as 8.7.1 counts constant strings.
    private enum Constancy {
        /// Only the values of string literals written in it, or `null` too.
        case string
        /// Only `null`.
        case null
    }

    /// A value in a text place, `typed` the value of `node` (8.7.1): a string literal on its own is words, which are
    /// kept (8.7.3); any other expression that gives a constant string is N0404 at the expression, since no
    /// translation reaches it. Whether the value stands there, as far as this rule says.
    mutating func textPlace(_ typed: Typed, at node: SyntaxNode) -> Bool {
        let inner = Self.unparenthesized(node)
        if let token = stringToken(inner) {
            if let words = typed.words { keepWords(words, of: span(token), heldBy: inner) }
            return true
        }
        guard constancy(of: inner) == .string else { return true }
        report(.textNeedsWords, at: node.span, rule: "8.7.1", "No translation reaches a string an expression "
               + "chooses. Choose between words with `if` in the view, each a string literal on its own.")
        return false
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

    /// The title of `button`, an alert button, the string literal `token`: a text place (8.7.1), whose words are
    /// kept (8.7.3).
    mutating func buttonTitle(_ token: Token, of button: SyntaxNode, in scope: LocalScope) {
        guard let words = string(token, expecting: .text, in: scope)?.words else { return }
        keepWords(words, of: span(token), heldBy: button)
    }

    /// N0105 at each string literal of the file that is not words and whose value the IR's clean-text rule
    /// refuses, an error of lowering (11.7): words lower into the catalog, where a direction mark is allowed, and
    /// every other string reaches the IR as it is written.
    mutating func reportTextTheIRRefuses() {
        for token in tree.lexed.tokens where token.kind == .stringLiteral || token.kind == .blockStringLiteral {
            let literal = span(token)
            guard !wordLiterals.contains(literal.start), let value = tree.value(ofString: token),
                  value.parts.contains(where: { part in
                      if case .text(let text) = part { !CleanText.isMet(by: text) } else { false }
                  })
            else { continue }
            report(.forbiddenCharacterInIR, at: literal, rule: "11.7", found: text(token),
                   step: .intermediateRepresentation, "This string reaches the IR as it is written, and the IR "
                   + "holds no control character and no direction mark. Words may hold a mark: write the string "
                   + "on its own in a text place, so it goes through the catalog.")
        }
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
