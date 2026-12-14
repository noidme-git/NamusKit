// Parameters and types (spec 5.5).

extension SyntaxReader {
    /// Parameters : `(` CommaList(Parameter)? `)`
    mutating func parameters() {
        parenthesizedList(.parameter, as: .parameters, allowsEmpty: true)
    }

    /// Parameter : Identifier `:` TypeSpec ( `=` Expression )? | `slot` Identifier Parameters? `?`?
    mutating func parameter() {
        let marker = builder.start()
        if isKeyword(.slot, at: position), isIdentifier(position + 1) {
            advance()
            advance()
            if isPunctuator(.openParenthesis, at: position) {
                parameters()
            }
            eat(.questionMark)
            builder.finish(marker, as: .slotParameter)
            return
        }
        expectIdentifier("a parameter's name")
        expect(.colon)
        typeSpec()
        if eat(.equals) {
            expression()
        }
        builder.finish(marker, as: .parameter)
    }

    /// TypeParameters : `<` CommaList(TypeParameter) `>`, with TypeParameter : TypeName ( `:` Identifier )?
    mutating func typeParameters() {
        let marker = builder.start()
        advance()
        repeat {
            let parameter = builder.start()
            expectTypeName("a type parameter's name, such as `T`")
            if eat(.colon) {
                expectIdentifier("a constraint, such as `equatable`")
            }
            builder.finish(parameter, as: .typeParameter)
        } while eat(.comma) && !isPunctuator(.greaterThan, at: position)
        closeAngle()
        builder.finish(marker, as: .typeParameters)
    }

    /// TypeSpec : TypeExpression Refinement? Mark?, with Mark : one of `sensitive` `plain`
    mutating func typeSpec() {
        let marker = builder.start()
        typeExpression()
        if isKeyword(.in, at: position) || isKeyword(.max, at: position) {
            refinement()
        }
        if isKeyword(.sensitive, at: position) || isKeyword(.plain, at: position) {
            advance()
        }
        builder.finish(marker, as: .typeSpec)
    }

    /// TypeExpression : `binding` Type | FunctionType | Type
    private mutating func typeExpression() {
        if isKeyword(.binding, at: position) {
            let marker = builder.start()
            advance()
            type()
            builder.finish(marker, as: .bindingType)
        } else if isPunctuator(.openParenthesis, at: position) {
            functionType()
        } else {
            type()
        }
    }

    /// FunctionType : `(` CommaList(Type)? `)` `->` Type
    private mutating func functionType() {
        let marker = builder.start()
        parenthesizedList(.type, as: nil, allowsEmpty: true)
        expect(.arrow)
        type()
        builder.finish(marker, as: .functionType)
    }

    /// Type : NamedType `?`?, with NamedType : ( TypeIdentifier `.` )* TypeWord TypeArguments? and
    /// TypeArguments : `<` CommaList(Type) `>`. Type arguments nest with a loop, since no bracket bounds them.
    mutating func type() {
        var open: [(type: SyntaxTreeBuilder.Marker, arguments: SyntaxTreeBuilder.Marker)] = []
        reading: while true {
            let marker = builder.start()
            namedTypeWords()
            if isPunctuator(.lessThan, at: position) {
                let arguments = builder.start()
                advance()
                open.append((marker, arguments))
                continue reading
            }
            eat(.questionMark)
            builder.finish(marker, as: .type)
            while let last = open.last {
                if eat(.comma), !isPunctuator(.greaterThan, at: position),
                   !isPunctuator(.greaterThanOrEquals, at: position) {
                    continue reading
                }
                closeAngle()
                builder.finish(last.arguments, as: .typeArguments)
                eat(.questionMark)
                builder.finish(last.type, as: .type)
                open.removeLast()
            }
            return
        }
    }

    /// The words of a NamedType: ( TypeIdentifier `.` )* TypeWord, where a TypeWord is a TypeName or a
    /// TypeIdentifier, an Identifier other than `binding`, `max`, `plain` and `sensitive`.
    private mutating func namedTypeWords() {
        while true {
            if isTypeName(position) {
                advance()
                return
            }
            guard isTypeIdentifier(position) else {
                unexpected(expected: "a type, such as `string` or `Product`", identifierOK: true)
                return
            }
            advance()
            guard eat(.dot) else { return }
        }
    }

    /// Whether the token at `index` is a TypeIdentifier.
    private func isTypeIdentifier(_ index: Int) -> Bool {
        guard isIdentifier(index) else { return false }
        switch keyword(index) {
        case .binding?, .max?, .plain?, .sensitive?: return false
        default: return true
        }
    }

    /// Reads the `>` that closes type arguments or type parameters. A `>=` in its place is N1041, and is read as
    /// the `>` it was meant to be.
    private mutating func closeAngle() {
        if eat(.greaterThan) { return }
        guard isPunctuator(.greaterThanOrEquals, at: position) else {
            unexpected(expected: "`,` or `>`")
            return
        }
        report(.typeClose, tokens[position].range, detectedAt: position, rule: "5.5", found: ">=",
               message: "`>` and `=` with no space between them are one token, `>=`. In a type, write `> =`.")
        advance()
    }

    /// Refinement : `in` SignedNumber `...` SignedNumber | `max` IntegerLiteral
    private mutating func refinement() {
        let marker = builder.start()
        if eat(.in) {
            signedNumber()
            expect(.ellipsis)
            signedNumber()
        } else {
            advance()
            expectKind(.integerLiteral, "a whole number, the most it holds")
        }
        builder.finish(marker, as: .refinement)
    }

    /// SignedNumber : `-`? NumberLiteral
    private mutating func signedNumber() {
        let marker = builder.start()
        eat(.minus)
        if isKind(.integerLiteral, at: position) || isKind(.decimalLiteral, at: position) {
            advance()
        } else {
            unexpected(expected: "a number")
        }
        builder.finish(marker, as: .signedNumber)
    }
}
