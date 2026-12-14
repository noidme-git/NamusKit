// Expressions (spec 5.9): one method per level of the precedence table, loosest first.

extension SyntaxReader {
    /// Expression : ConditionalExpression
    mutating func expression() {
        conditionalExpression()
    }

    /// ConditionalExpression : CoalesceExpression ( `?` Expression `:` Expression )?. Conditionals nest in their
    /// middle and their end with no bracket around them, so they are read with a loop: each open conditional
    /// waits for its `:` and then its last Expression.
    private mutating func conditionalExpression() {
        var open: [(marker: SyntaxTreeBuilder.Marker, awaitsColon: Bool)] = []
        reading: while true {
            let marker = builder.start()
            coalesceExpression()
            if eat(.questionMark) {
                open.append((marker, true))
                continue reading
            }
            while let last = open.last {
                if last.awaitsColon {
                    open[open.count - 1].awaitsColon = false
                    if expect(.colon) { continue reading }
                }
                builder.finish(last.marker, as: .conditionalExpression)
                open.removeLast()
            }
            return
        }
    }

    /// CoalesceExpression : OrExpression ( `??` CoalesceExpression )?, read with a loop: `a ?? b ?? c` is
    /// `a ?? (b ?? c)`.
    private mutating func coalesceExpression() {
        var markers: [SyntaxTreeBuilder.Marker] = []
        while true {
            let marker = builder.start()
            orExpression()
            guard eat(.doubleQuestionMark) else { break }
            markers.append(marker)
        }
        for marker in markers.reversed() {
            builder.finish(marker, as: .binaryExpression)
        }
    }

    /// OrExpression : AndExpression ( `||` AndExpression )*
    private mutating func orExpression() {
        let marker = builder.start()
        andExpression()
        while eat(.doubleBar) {
            andExpression()
            builder.finish(marker, as: .binaryExpression)
        }
    }

    /// AndExpression : EqualityExpression ( `&&` EqualityExpression )*
    private mutating func andExpression() {
        let marker = builder.start()
        equalityExpression()
        while eat(.doubleAmpersand) {
            equalityExpression()
            builder.finish(marker, as: .binaryExpression)
        }
    }

    /// EqualityExpression : RelationalExpression ( EqualityOperator RelationalExpression )?. A second operator is
    /// N1033.
    private mutating func equalityExpression() {
        let marker = builder.start()
        relationalExpression()
        var operators = 0
        while isPunctuator(.doubleEquals, at: position) || isPunctuator(.notEquals, at: position) {
            if operators > 0 { chainedComparison() }
            operators += 1
            advance()
            relationalExpression()
            builder.finish(marker, as: .binaryExpression)
        }
    }

    /// RelationalExpression : AdditiveExpression ( RelationalOperator AdditiveExpression )?. A second operator is
    /// N1033.
    private mutating func relationalExpression() {
        let marker = builder.start()
        additiveExpression()
        var operators = 0
        while isRelationalOperator(position) {
            if operators > 0 { chainedComparison() }
            operators += 1
            advance()
            additiveExpression()
            builder.finish(marker, as: .binaryExpression)
        }
    }

    /// N1033 at the comparison operator at the reading position, the second of a chain.
    private mutating func chainedComparison() {
        report(.chainedComparison, tokens[position].range, detectedAt: position, rule: "5.9", found: text(position),
               message: "Comparisons do not chain. Write `a < b && b < c`.")
    }

    /// Whether the token at `index` is one of `<` `<=` `>` `>=`.
    private func isRelationalOperator(_ index: Int) -> Bool {
        switch punctuator(index) {
        case .lessThan?, .lessThanOrEquals?, .greaterThan?, .greaterThanOrEquals?: true
        default: false
        }
    }

    /// Whether the token at `index` is a CompareOperator (5.10): an equality or a relational operator.
    func isCompareOperator(_ index: Int) -> Bool {
        isRelationalOperator(index) || isPunctuator(.doubleEquals, at: index) || isPunctuator(.notEquals, at: index)
    }

    /// AdditiveExpression : MultiplicativeExpression ( AdditiveOperator MultiplicativeExpression )*
    private mutating func additiveExpression() {
        let marker = builder.start()
        multiplicativeExpression()
        while eat(.plus) || eat(.minus) {
            multiplicativeExpression()
            builder.finish(marker, as: .binaryExpression)
        }
    }

    /// MultiplicativeExpression : UnaryExpression ( MultiplicativeOperator UnaryExpression )*
    private mutating func multiplicativeExpression() {
        let marker = builder.start()
        unaryExpression()
        while eat(.asterisk) || eat(.slash) || eat(.percent) {
            unaryExpression()
            builder.finish(marker, as: .binaryExpression)
        }
    }

    /// UnaryExpression : PrefixOperator? PostfixExpression. A second prefix is N1034.
    mutating func unaryExpression() {
        guard isPrefixOperator(position) else {
            postfixExpression()
            return
        }
        let marker = builder.start()
        advance()
        while isPrefixOperator(position) {
            report(.doublePrefix, tokens[position].range, detectedAt: position, rule: "5.9", found: text(position),
                   message: "One prefix only: write `x` for `!!x`.")
            advance()
        }
        postfixExpression()
        builder.finish(marker, as: .prefixExpression)
    }

    /// Whether the token at `index` is `!` or `-`.
    private func isPrefixOperator(_ index: Int) -> Bool {
        isPunctuator(.exclamationMark, at: index) || isPunctuator(.minus, at: index)
    }

    /// Whether the token at `index` can start a UnaryExpression.
    func canStartUnary(_ index: Int) -> Bool {
        if isLiteral(index) || isIdentifier(index) || isTypeName(index) { return true }
        switch punctuator(index) {
        case .exclamationMark?, .minus?, .dot?, .openParenthesis?, .openBracket?: return true
        default: return false
        }
    }

    /// PostfixExpression : Primary PostfixOperation*, where a PostfixOperation is `.` and a name, `.` `with` and
    /// Arguments, an index in `[ ]`, or Arguments.
    mutating func postfixExpression() {
        let marker = builder.start()
        let start = position
        primary()
        guard position > start else { return }
        while true {
            if eat(.dot) {
                if eat(.with) {
                    arguments()
                    builder.finish(marker, as: .recordUpdateExpression)
                    continue
                }
                if isIdentifier(position) || isTypeName(position) {
                    advance()
                } else {
                    unexpected(expected: "a member's name", identifierOK: true)
                }
                builder.finish(marker, as: .memberExpression)
            } else if isPunctuator(.openBracket, at: position) {
                let inner = depth[position] + 1
                advance()
                expression()
                close(.closeBracket, inner: inner)
                builder.finish(marker, as: .indexExpression)
            } else if isPunctuator(.openParenthesis, at: position) {
                arguments()
                builder.finish(marker, as: .callExpression)
            } else {
                return
            }
        }
    }

    /// Primary : Literal | Identifier | TypeName | ImplicitMember | `(` Expression `)` | CollectionLiteral. A `try`
    /// or `await` here is N1039: an effect call stands alone (5.7).
    private mutating func primary() {
        if isLiteral(position) {
            let marker = builder.start()
            advance()
            builder.finish(marker, as: .literalExpression)
        } else if isIdentifier(position) || isTypeName(position) {
            let marker = builder.start()
            advance()
            builder.finish(marker, as: .nameExpression)
        } else if isPunctuator(.dot, at: position) {
            implicitMember()
        } else if isPunctuator(.openParenthesis, at: position) {
            parenthesizedExpression()
        } else if isPunctuator(.openBracket, at: position) {
            collectionLiteral()
        } else if isKeyword(.try, at: position) || isKeyword(.await, at: position) {
            effectInExpression()
        } else {
            unexpected(expected: "an expression", identifierOK: true)
        }
    }

    /// A `try` or `await` inside an expression: N1039 at the word. What follows it is read as the effect call it
    /// starts. Each `try` or `await` right after it starts an effect call inside that one; the run is read in a loop
    /// and its calls finished from the innermost out, so no bracket need bound how long it is.
    private mutating func effectInExpression() {
        report(.effectNotAlone, tokens[position].range, detectedAt: position, rule: "5.7", found: text(position),
               message: "`try` and `await` start an effect call, which stands alone. Name its result with `let`, "
                + "then use it.")
        var markers: [SyntaxTreeBuilder.Marker] = []
        repeat {
            markers.append(builder.start())
            if eat(.try) {
                eat(.questionMark)
                eat(.await)
            } else {
                advance()
            }
        } while isKeyword(.try, at: position) || isKeyword(.await, at: position)
        postfixExpression()
        for marker in markers.reversed() {
            builder.finish(marker, as: .effectCall)
        }
    }

    /// ImplicitMember : `.` CaseName Arguments?, where a CaseName is any name that starts with a lowercase letter.
    private mutating func implicitMember() {
        let marker = builder.start()
        advance()
        if isLowerName(position) {
            advance()
        } else {
            unexpected(expected: "a case's name, such as `small`")
        }
        if isPunctuator(.openParenthesis, at: position) {
            arguments()
        }
        builder.finish(marker, as: .implicitMemberExpression)
    }

    /// `(` Expression `)`
    private mutating func parenthesizedExpression() {
        let marker = builder.start()
        let inner = depth[position] + 1
        advance()
        expression()
        close(.closeParenthesis, inner: inner)
        builder.finish(marker, as: .parenthesizedExpression)
    }

    /// CollectionLiteral : `[` `]` | `[` `:` `]` | `[` CommaList(Expression) `]` | `[` CommaList(MapEntry) `]`, with
    /// MapEntry : Expression `:` Expression. After `[`, a first expression followed by `:` makes a map (A10).
    private mutating func collectionLiteral() {
        let marker = builder.start()
        let inner = depth[position] + 1
        advance()
        var kind = SyntaxKind.listLiteral
        if eat(.colon) {
            kind = .mapLiteral
        } else if !isPunctuator(.closeBracket, at: position) {
            let first = builder.start()
            expression()
            if eat(.colon) {
                kind = .mapLiteral
                expression()
                builder.finish(first, as: .mapEntry)
            }
            while eat(.comma) {
                if isPunctuator(.closeBracket, at: position), depth[position] == inner { break }
                let element = builder.start()
                expression()
                if kind == .mapLiteral {
                    expect(.colon)
                    expression()
                    builder.finish(element, as: .mapEntry)
                }
            }
        }
        close(.closeBracket, inner: inner)
        builder.finish(marker, as: kind)
    }

    /// Arguments : `(` CommaList(Argument)? `)`
    mutating func arguments() {
        parenthesizedList(.argument, as: .arguments, allowsEmpty: true)
    }

    /// Argument : ( Identifier `:` )? ArgumentValue. An Identifier and `:` are a label (A8).
    mutating func argument() {
        let marker = builder.start()
        if isIdentifier(position), isPunctuator(.colon, at: position + 1) {
            advance()
            advance()
        }
        argumentValue()
        builder.finish(marker, as: .argument)
    }

    /// ArgumentValue : Lambda | BindingReference | Expression. An Identifier and `=>`, or `(`, an Identifier and
    /// `,`, start a lambda (A8, A9); `(x) => e` is N1037, found at the `=>`.
    mutating func argumentValue() {
        if isIdentifier(position), isPunctuator(.fatArrow, at: position + 1) {
            lambda()
            return
        }
        if isPunctuator(.openParenthesis, at: position), isIdentifier(position + 1),
           isPunctuator(.comma, at: position + 2) {
            lambda()
            return
        }
        if isPunctuator(.dollar, at: position) {
            bindingReference()
            return
        }
        let marker = builder.start()
        let start = position
        expression()
        guard isPunctuator(.fatArrow, at: position), position - start == 3,
              isPunctuator(.openParenthesis, at: start), isIdentifier(start + 1),
              isPunctuator(.closeParenthesis, at: start + 2) else { return }
        report(.parenthesizedLambda, range(from: start, to: position), detectedAt: position, rule: "5.9",
               message: "A lambda with one parameter has no parentheses: write `\(text(start + 1)) => …`.")
        advance()
        expression()
        builder.finish(marker, as: .lambda)
    }

    /// Lambda : Identifier `=>` Expression | `(` Identifier ( `,` Identifier )+ `)` `=>` Expression
    private mutating func lambda() {
        let marker = builder.start()
        if isPunctuator(.openParenthesis, at: position) {
            let inner = depth[position] + 1
            advance()
            repeat {
                expectIdentifier("a parameter's name")
            } while eat(.comma)
            close(.closeParenthesis, inner: inner)
        } else {
            advance()
        }
        expect(.fatArrow)
        expression()
        builder.finish(marker, as: .lambda)
    }

    /// BindingReference : `$` Identifier ( `.` Identifier )*
    mutating func bindingReference() {
        let marker = builder.start()
        advance()
        expectIdentifier("the name of a state")
        while eat(.dot) {
            expectIdentifier("a field's name")
        }
        builder.finish(marker, as: .bindingReference)
    }
}
