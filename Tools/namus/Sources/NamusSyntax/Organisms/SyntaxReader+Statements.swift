// Statements (spec 5.7, 5.8, 5.10), picked by the start tables of 5.11.

extension SyntaxReader {
    /// Block[C] : `{` LinesOf(Statement[C])? `}`. Gives the index of its `}`, or nil when reading found none.
    @discardableResult
    mutating func block(_ context: Context) -> Int? {
        bracedLines(.statements(context), as: .block)
    }

    /// Statement[C], as the start table of 5.11 for its context picks it.
    mutating func statement(_ context: Context) {
        switch context {
        case .view: viewStatement(inCallBlock: false)
        case .action: actionStatement()
        case .function: functionStatement()
        case .test: testStatement()
        }
    }

    /// Whether the token at `index` can start a statement in `context` (5.11).
    func canStartStatement(_ context: Context, at index: Int) -> Bool {
        switch context {
        case .view:
            return isControlStart(index) || isTypeName(index) || isIdentifier(index)
        case .action:
            switch keyword(index) {
            case .if?, .for?, .match?, .let?, .do?, .return?, .try?, .await?: return true
            default:
                return isIdentifier(index) || isTypeName(index) || isLiteral(index)
                    || isPunctuator(.openParenthesis, at: index) || isPunctuator(.openBracket, at: index)
            }
        case .function:
            return isControlStart(index) || isKeyword(.let, at: index) || isKeyword(.return, at: index)
        case .test:
            return isKeyword(.let, at: index) || isIdentifier(index)
        }
    }

    /// `if`, `for` or `match`, in `context`.
    mutating func controlStatement(_ context: Context) {
        switch keyword(position) {
        case .if?: ifStatement(context)
        case .for?: forStatement(context)
        default: matchStatement(context)
        }
    }

    /// Statement[Action], as the start table of 5.11 picks it.
    private mutating func actionStatement() {
        let first = position
        guard lineStartCode(first) == nil else {
            unexpected(at: first, expected: "a statement", itemStart: true)
            return
        }
        switch keyword(first) {
        case .if?, .for?, .match?: controlStatement(.action)
        case .let?: letStatement(.action)
        case .do?: doStatement()
        case .return?: returnStatement(.action)
        case .try?, .await?: effectCall()
        default:
            if isIdentifier(first) || isTypeName(first) || isLiteral(first)
                || isPunctuator(.openParenthesis, at: first) || isPunctuator(.openBracket, at: first) {
                expressionStatement()
            } else {
                unexpected(at: first, expected: "a statement", itemStart: true, identifierOK: true)
            }
        }
    }

    /// Statement[Func], as the start table of 5.11 picks it.
    private mutating func functionStatement() {
        let first = position
        guard lineStartCode(first) == nil else {
            unexpected(at: first, expected: "a statement", itemStart: true)
            return
        }
        switch keyword(first) {
        case .if?, .for?, .match?: controlStatement(.function)
        case .let?: letStatement(.function)
        case .return?: returnStatement(.function)
        default: unexpected(at: first, expected: "`let`, `return`, `if`, `for` or `match`", itemStart: true)
        }
    }

    /// Statement[Test] : LetStatement[Func] | Expectation | Phrase, as the start table of 5.11 picks it.
    private mutating func testStatement() {
        let first = position
        if lineStartCode(first) != nil {
            unexpected(at: first, expected: "a step", itemStart: true)
        } else if isKeyword(.let, at: first) {
            letStatement(.test)
        } else if isKeyword(.expect, at: first), isIdentifier(first + 1) {
            expectation()
        } else if isIdentifier(first) {
            phrase()
        } else {
            unexpected(at: first, expected: "a step, such as `tap`", itemStart: true, identifierOK: true)
        }
    }

    /// LetStatement[Action] : `let` Identifier ( `:` TypeSpec )? `=` Value; in `[Func]` and `[Test]` the value is an
    /// Expression.
    private mutating func letStatement(_ context: Context) {
        let marker = builder.start()
        advance()
        expectIdentifier("a name for the value")
        if eat(.colon) {
            typeSpec()
        }
        expect(.equals)
        if context == .action {
            value()
        } else {
            expression()
        }
        builder.finish(marker, as: .letStatement)
    }

    /// Value : EffectCall | Expression
    private mutating func value() {
        if isKeyword(.try, at: position) || isKeyword(.await, at: position) {
            effectCall()
        } else {
            expression()
        }
    }

    /// EffectCall : `try` `?`? `await`? PostfixExpression | `await` PostfixExpression. It stands alone: a token
    /// after it other than the end of the statement is N1039, with the span of its first word (5.7).
    private mutating func effectCall() {
        let marker = builder.start()
        let first = position
        if eat(.try) {
            eat(.questionMark)
            eat(.await)
        } else {
            advance()
        }
        postfixExpression()
        builder.finish(marker, as: .effectCall)
        if !isNewline(position), !isPunctuator(.closeBrace, at: position), position < limit {
            effectNotAlone(word: first, detectedAt: position)
        }
    }

    /// N1039 with the span of the `try` or `await` at `word`, found at the token at `index`: an effect call is a whole
    /// statement, the whole value of a `let` or the whole right side of an assignment (5.7).
    mutating func effectNotAlone(word: Int, detectedAt index: Int) {
        report(.effectNotAlone, tokens[word].range, detectedAt: index, rule: "5.7", found: text(word),
               message: "An effect call stands alone, and `await` starts it. Name its result with `let`, then use it.")
    }

    /// `return` in `[Action]`, and `return` Expression in `[Func]`.
    private mutating func returnStatement(_ context: Context) {
        let marker = builder.start()
        advance()
        if context == .function {
            expression()
        }
        builder.finish(marker, as: .returnStatement)
    }

    /// ExpressionStatement : Expression ( `=` Value )?. Without `=` the Expression is a call, or N1044; with it, its
    /// left side is a name path, or N1042 (5.7, A6).
    private mutating func expressionStatement() {
        let marker = builder.start()
        let first = position
        expression()
        let last = position - 1
        if isPunctuator(.equals, at: position) {
            if let target = builder.lastNode(), !isNamePath(target) {
                report(.assignmentTarget, range(from: first, to: last), detectedAt: position, rule: "5.7",
                       message: "Only a name, or names joined by `.`, can be assigned.")
            }
            advance()
            value()
        } else if position > first, builder.kindOfLastNode(since: marker) != .callExpression {
            report(.valueStatement, range(from: first, to: last), detectedAt: position, rule: "5.7",
                   message: "A statement that is a value and not a call does nothing.")
        }
        builder.finish(marker, as: .expressionStatement)
    }

    /// Whether `node` is a name, or names joined by `.`, with no call and no index.
    private func isNamePath(_ node: SyntaxTree.Node) -> Bool {
        var node = node
        while true {
            switch node.kind {
            case .nameExpression:
                return node.tokens.count == 1 && isIdentifier(node.tokens.lowerBound)
            case .memberExpression:
                let children = builder.children(of: node)
                guard children.count == 3, case .node(let base)? = children.first,
                      case .token(let name)? = children.last, isIdentifier(name) else { return false }
                node = builder.node(base)
            default:
                return false
            }
        }
    }

    /// DoStatement : `do` Block[Action] `catch` Identifier? Block[Action] ( `finally` Block[Action] )?
    private mutating func doStatement() {
        let marker = builder.start()
        advance()
        block(.action)
        if isNewline(position), isKeyword(.catch, at: position + 1) {
            // N1032 at the `catch` (5.12, step 1); the statement is read as if it were on the line before.
            unexpected(expected: "`catch`")
            advance()
        }
        if expect(.catch) {
            if isIdentifier(position) {
                advance()
            } else {
                probeIdentifier()
            }
            block(.action)
            if eat(.finally) {
                block(.action)
            }
        }
        builder.finish(marker, as: .doStatement)
    }

    /// IfStatement[C] : `if` Expression Block[C] ( `else` ElseBranch[C] )?, where ElseBranch[C] is IfStatement[C] or
    /// Block[C]. A chain of `else if` is read with a loop, each `if` inside the one before.
    private mutating func ifStatement(_ context: Context) {
        var markers: [SyntaxTreeBuilder.Marker] = []
        while true {
            markers.append(builder.start())
            advance()
            expression()
            block(context)
            guard eat(.else) else { break }
            guard isKeyword(.if, at: position) else {
                block(context)
                break
            }
        }
        for marker in markers.reversed() {
            builder.finish(marker, as: .ifStatement)
        }
    }

    /// ForStatement[C] : `for` ForNames `in` Expression Block[C], with `key` Expression before the block in
    /// `[View]`; ForNames : Identifier ( `,` Identifier )?
    private mutating func forStatement(_ context: Context) {
        let marker = builder.start()
        advance()
        expectIdentifier("a name for each item")
        if eat(.comma) {
            expectIdentifier("a name for the position")
        }
        expect(.in)
        expression()
        if context == .view {
            if expect(.key) {
                expression()
            }
        }
        block(context)
        builder.finish(marker, as: .forStatement)
    }

    /// MatchStatement[C] : `match` Expression `{` LinesOf(MatchArm[C]) `}`
    private mutating func matchStatement(_ context: Context) {
        let marker = builder.start()
        advance()
        expression()
        bracedLines(.arms(context), as: .armBlock, required: true)
        builder.finish(marker, as: .matchStatement)
    }

    /// MatchArm[C] : `case` CommaChain(Pattern) `=>` ArmBody[C]
    mutating func matchArm(_ context: Context) {
        let marker = builder.start()
        if expect(.case) {
            repeat {
                pattern()
            } while eat(.comma)
            expect(.fatArrow)
            armBody(context)
        }
        builder.finish(marker, as: .matchArm)
    }

    /// Pattern : `.` CaseName PatternNames? | `_`
    private mutating func pattern() {
        let marker = builder.start()
        if eat(.underscore) {
            // The wildcard.
        } else if eat(.dot) {
            if isLowerName(position) {
                advance()
            } else {
                unexpected(expected: "a case's name, such as `loaded`")
            }
            if isPunctuator(.openParenthesis, at: position) {
                parenthesizedList(.name, as: .patternNames, allowsEmpty: false)
            }
        } else {
            unexpected(expected: "a pattern: `.` and a case's name, or `_`")
        }
        builder.finish(marker, as: .pattern)
    }

    /// ArmBody[C] : `{` `}` | Statement[C] ( NEWLINE [lookahead ∉ {`case`, `}`}] Statement[C] )*. An arm with no
    /// statement is N1040; a `{` that is not the empty arm's is N1049, found at the token after it (5.8).
    private mutating func armBody(_ context: Context) {
        let marker = builder.start()
        defer { builder.finish(marker, as: .armBody) }
        if isPunctuator(.openBrace, at: position) {
            if isPunctuator(.closeBrace, at: position + 1) {
                advance()
                advance()
                return
            }
            report(.bracedArm, tokens[position].range, detectedAt: position + 1, rule: "5.8", found: "{",
                   message: "An arm's statements are not in braces. Write them after `=>`; `{}` alone is the arm "
                    + "that does nothing.")
            block(context)
            return
        }
        if position >= limit || isKeyword(.case, at: position) || isPunctuator(.closeBrace, at: position) {
            let end = lexed.source.bytes.count
            report(.emptyArm, position < limit ? tokens[position].range : end..<end, detectedAt: position,
                   rule: "5.8", found: found(position),
                   message: "An arm needs a statement. Write `{}` for an arm that does nothing.")
            return
        }
        armStatements(context, inner: depth[position])
    }

    /// The statements of an arm, one per line, up to the line end before the next `case` or the `}` of the match.
    private mutating func armStatements(_ context: Context, inner: Int) {
        let list = LineList.armStatements(context)
        lists.append(list)
        defer { lists.removeLast() }
        while true {
            let start = position
            statement(context)
            if !(isNewline(position) && depth[position] == inner), !atEndOfLines(inner) {
                let next = position
                let startsItem = position > start && canStart(list, at: next)
                unexpected(at: next, expected: "a line end after the statement", startsItem: startsItem)
                if startsItem {
                    if isKeyword(.case, at: next) { return }
                    continue
                }
                skipItem(inner: inner)
            }
            guard isNewline(position), depth[position] == inner else { return }
            let next = position + 1
            if next >= limit || isKeyword(.case, at: next) || isPunctuator(.closeBrace, at: next) { return }
            advance()
            isRecovering = false
        }
    }
}
