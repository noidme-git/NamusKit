// Clauses, examples, phrases, prompts and generated regions (spec 5.10).

extension SyntaxReader {
    /// Clause : `uses` CommaChain(UseName) | `may` CommaChain(QualifiedName) | `must` CommaChain(Phrase) |
    /// `never` CommaChain(Phrase) | `needs` CommaChain(QualifiedName) | `limits` CommaChain(Phrase)
    mutating func clause() {
        let marker = builder.start()
        let word = keyword(position)
        advance()
        repeat {
            switch word {
            case .uses?: useName()
            case .may?, .needs?: qualifiedName()
            default: phrase()
            }
        } while eat(.comma)
        builder.finish(marker, as: .clause)
    }

    /// UseName : ( Identifier `.` )* UseWord, where a UseWord is a TypeName or an Identifier.
    private mutating func useName() {
        let marker = builder.start()
        while true {
            if isTypeName(position) {
                advance()
                break
            }
            guard expectIdentifier("a name, such as `Text` or `ui.Badge`"), eat(.dot) else { break }
        }
        builder.finish(marker, as: .useName)
    }

    /// QualifiedName : Identifier ( `.` Identifier )*
    private mutating func qualifiedName() {
        let marker = builder.start()
        expectIdentifier("a name, such as `network`")
        while eat(.dot) {
            expectIdentifier("a name after `.`")
        }
        builder.finish(marker, as: .qualifiedName)
    }

    /// Example : `example` StringLiteral `{` LinesOf(ExampleItem)? `}`
    mutating func example() {
        let marker = builder.start()
        advance()
        expectKind(.stringLiteral, "the example's name, a string")
        bracedLines(.exampleItems, as: .exampleBlock)
        builder.finish(marker, as: .example)
    }

    /// ExampleItem : `given` CommaChain(GivenArgument) | Expectation
    mutating func exampleItem() {
        if isKeyword(.given, at: position) {
            let marker = builder.start()
            advance()
            repeat {
                givenArgument()
            } while eat(.comma)
            builder.finish(marker, as: .givenLine)
        } else if isKeyword(.expect, at: position) {
            expectation()
        } else {
            unexpected(expected: "`given` or `expect`")
        }
    }

    /// GivenArgument : Identifier `:` ArgumentValue
    private mutating func givenArgument() {
        let marker = builder.start()
        expectIdentifier("an input's name")
        expect(.colon)
        argumentValue()
        builder.finish(marker, as: .givenArgument)
    }

    /// Expectation : `expect` CommaChain(Phrase)
    mutating func expectation() {
        let marker = builder.start()
        advance()
        repeat {
            phrase()
        } while eat(.comma)
        builder.finish(marker, as: .expectation)
    }

    /// Phrase : Identifier PhraseOperand*, where a PhraseOperand is a CompareOperator or a UnaryExpression. An
    /// operand ends where a PostfixExpression can't go on (A21).
    mutating func phrase() {
        let marker = builder.start()
        expectIdentifier("a check word, such as `shows`")
        while true {
            if isCompareOperator(position) {
                advance()
            } else if canStartUnary(position) {
                unaryExpression()
            } else {
                probeIdentifier()
                break
            }
        }
        builder.finish(marker, as: .phrase)
    }

    /// Says : `says` TextLiteral, and PromptText : `instructions` TextLiteral | `asks` TextLiteral, as a node of
    /// `kind`; a TextLiteral is a StringLiteral or a BlockStringLiteral.
    mutating func textMember(_ kind: SyntaxKind) {
        let marker = builder.start()
        advance()
        if isKind(.stringLiteral, at: position) || isKind(.blockStringLiteral, at: position) {
            advance()
        } else {
            unexpected(expected: "a string")
        }
        builder.finish(marker, as: kind)
    }

    /// GenRegion[Members] : `gen` GenHash MemberBlock, and GenRegion[Function] : `gen` GenHash FunctionBlock.
    mutating func genRegion(function: Bool) {
        let marker = builder.start()
        advance()
        expectKind(.generatedCodeHash, "the region's hash: `@sha256:` and 64 hexadecimal digits")
        if function {
            functionBlock()
        } else {
            memberBlock()
        }
        builder.finish(marker, as: .genRegion)
    }
}
