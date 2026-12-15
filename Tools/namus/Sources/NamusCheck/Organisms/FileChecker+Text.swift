import NamusSyntax

// Text places (spec 8.7.1, 8.7.2): a string literal on its own there is words; any other expression that gives a
// constant string stands there as no translation reaches it (N0404); an interpolation stands only in a string
// literal in a text place (N1201); and what the text places read and the arguments can give, for the rule of no
// words through a `string` parameter, which TextReach settles. A string that is not words reaches the IR as it is
// written (11.7).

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
    /// translation reaches it. The parameters it reads are kept for TextReach. Whether the value stands there, as
    /// far as this rule says.
    mutating func textPlace(_ typed: Typed, at node: SyntaxNode, in scope: LocalScope) -> Bool {
        keepReads(of: node, in: scope)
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
        if let value = tree.value(ofString: token) { keepReads(Self.interpolatedNames(in: value), in: scope) }
    }

    // MARK: - No words through a `string` parameter

    /// Keeps, for TextReach, the parameters of the declaration being checked that the value `node` of a text place
    /// reads: each name it holds, at any depth, and the first name of each interpolation of a string literal in it.
    private mutating func keepReads(of node: SyntaxNode, in scope: LocalScope) {
        var names: [String] = []
        var pending = [node]
        while let next = pending.popLast() {
            pending += next.nodes
            if next.kind == .nameExpression, let token = next.tokens.first { names.append(text(token)) }
            if let token = stringToken(next), let value = tree.value(ofString: token) {
                names += Self.interpolatedNames(in: value)
            }
        }
        keepReads(names, in: scope)
    }

    /// Keeps, for TextReach, each of `names` that names a parameter of the declaration being checked where `scope`
    /// is, as read by a text place.
    private mutating func keepReads(_ names: [String], in scope: LocalScope) {
        guard let declarationName else { return }
        for name in names {
            guard let parameter = parameterNamed(name, in: scope) else { continue }
            textReach.addRead(TextReach.Parameter(declaration: declarationName, name: parameter))
        }
    }

    /// Keeps, for TextReach, the argument `node` given to `parameter`: the parameters of the declaration being
    /// checked that it can give, and its span when it can give a string literal without an interpolation and the
    /// parameter `takesString`, a `string` or a `string?`.
    mutating func keepArgument(
        _ node: SyntaxNode, to parameter: TextReach.Parameter, takesString: Bool, in scope: LocalScope
    ) {
        guard let declarationName else { return }
        let given = Self.given(by: node)
        let gives = given.compactMap { expression -> TextReach.Parameter? in
            guard expression.kind == .nameExpression, let token = expression.tokens.first,
                  let name = parameterNamed(text(token), in: scope) else { return nil }
            return TextReach.Parameter(declaration: declarationName, name: name)
        }
        let givesWords = takesString && given.contains { plainString($0) != nil }
        textReach.addArgument(TextReach.Argument(
            target: parameter, gives: Set(gives), words: givesWords ? (tree.source.path, node.span) : nil))
    }

    /// The parameter of the declaration being checked that `name` names where `scope` is, if it names one.
    private func parameterNamed(_ name: String, in scope: LocalScope) -> String? {
        guard case .parameter(let parameter)? = (scope.lookup(name) ?? declaration[name])?.resolution else {
            return nil
        }
        return parameter
    }

    /// What `node` can give (8.7.1): itself, and for a parenthesised expression, a `? :` or a `??`, also what the
    /// expression inside, each branch or each operand can give.
    private static func given(by node: SyntaxNode) -> [SyntaxNode] {
        switch node.kind {
        case .parenthesizedExpression:
            [node] + node.nodes.prefix(1).flatMap(given(by:))
        case .conditionalExpression where node.nodes.count == 3:
            [node] + node.nodes.dropFirst().flatMap(given(by:))
        case .binaryExpression where node.ownTokens.first?.kind == .punctuator(.doubleQuestionMark):
            [node] + node.nodes.flatMap(given(by:))
        default:
            [node]
        }
    }

    /// The first name of each interpolation of `value`: the name each one reads.
    private static func interpolatedNames(in value: StringLiteralValue) -> [String] {
        value.parts.compactMap { part in
            guard case .interpolation(let path, _) = part else { return nil }
            return String(path.prefix { $0 != "." && $0 != "[" })
        }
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
