// The file and its declarations (spec 5.2, 5.3).

extension SyntaxReader {
    /// File : Import* Declaration ( NEWLINE Declaration )* NEWLINE?
    mutating func file() {
        lists.append(.declarations)
        defer { lists.removeLast() }
        while isKeyword(.import, at: position) {
            importDeclaration()
        }
        lines(.declarations, inner: 0, required: true)
    }

    /// Import : `import` Identifier StringLiteral NEWLINE
    mutating func importDeclaration() {
        let marker = builder.start()
        advance()
        expectIdentifier("the module's name, such as `ui`")
        expectKind(.stringLiteral, "the module's path, a string")
        if !isNewline(position) {
            unexpected(expected: "a line end after the import")
            skipItem(inner: 0)
        }
        if isNewline(position) {
            advance()
            isRecovering = false
        }
        builder.finish(marker, as: .importDeclaration)
    }

    /// Declaration : `public`? DeclarationBody
    mutating func declaration() {
        let marker = builder.start()
        eat(.public)
        let kind: SyntaxKind
        switch keyword(position) {
        case .screen?: kind = .screenDeclaration
        case .molecule?, .organism?, .template?: kind = .componentDeclaration
        case .model?: kind = .modelDeclaration
        case .type?: kind = .recordDeclaration
        case .enum?: kind = .enumDeclaration
        case .func?: kind = .functionDeclaration
        case .prompt?: kind = .promptDeclaration
        case .endpoint?: kind = .endpointDeclaration
        case .app?: kind = .appDeclaration
        case .package?: kind = .packageDeclaration
        case .test?: kind = .testDeclaration
        default:
            unexpected(expected: "a declaration, such as `screen`, `type` or `func`")
            builder.finish(marker, as: .error)
            return
        }
        advance()
        declarationBody(kind)
        builder.finish(marker, as: kind)
    }

    /// Whether the token at `index` can start a declaration: a word the keyword table puts at the start of a
    /// declaration (4.10.2), or `package`, which starts a package manifest (4.10.3). Of those words, `import` starts
    /// none: imports come before the declarations, and ``file()`` reads them (5.2).
    func isDeclarationStart(_ index: Int) -> Bool {
        guard let keyword = keyword(index), keyword != .import else { return false }
        return keyword.positions.contains(.declarationStart) || keyword.positions.contains(.packageManifest)
    }

    /// The rest of a declaration of `kind`, after its first word.
    private mutating func declarationBody(_ kind: SyntaxKind) {
        switch kind {
        case .screenDeclaration: screenDeclaration()
        case .componentDeclaration: componentDeclaration()
        case .modelDeclaration: modelDeclaration()
        case .recordDeclaration: recordDeclaration()
        case .enumDeclaration: enumDeclaration()
        case .functionDeclaration: functionDeclaration()
        case .promptDeclaration: promptDeclaration()
        case .endpointDeclaration: endpointDeclaration()
        case .appDeclaration: appDeclaration()
        case .packageDeclaration: packageDeclaration()
        default: testDeclaration()
        }
    }

    /// ScreenDeclaration : `screen` TypeName Parameters MemberBlock
    private mutating func screenDeclaration() {
        expectTypeName("the screen's name, such as `Home`")
        parameters()
        memberBlock()
    }

    /// ComponentDeclaration : Level TypeName TypeParameters? Parameters MemberBlock
    private mutating func componentDeclaration() {
        expectTypeName("the component's name, such as `PriceBlock`")
        if isPunctuator(.lessThan, at: position) { typeParameters() }
        parameters()
        memberBlock()
    }

    /// ModelDeclaration : `model` TypeName MemberBlock
    private mutating func modelDeclaration() {
        expectTypeName("the model's name")
        memberBlock()
    }

    /// RecordDeclaration : `type` TypeName TypeParameters? `{` LinesOf(Field)? `}`
    private mutating func recordDeclaration() {
        expectTypeName("the record's name, such as `Product`")
        if isPunctuator(.lessThan, at: position) { typeParameters() }
        bracedLines(.fields, as: .fieldBlock)
    }

    /// Field : Identifier `:` TypeSpec
    mutating func field() {
        let marker = builder.start()
        expectIdentifier("a field's name")
        expect(.colon)
        typeSpec()
        builder.finish(marker, as: .field)
    }

    /// EnumDeclaration : `enum` TypeName TypeParameters? `{` LinesOf(EnumCase)? `}`
    private mutating func enumDeclaration() {
        expectTypeName("the enumeration's name, such as `Delivery`")
        if isPunctuator(.lessThan, at: position) { typeParameters() }
        bracedLines(.cases, as: .caseBlock)
    }

    /// EnumCase : `case` Identifier ( `(` CommaList(Field) `)` )?
    mutating func enumCase() {
        let marker = builder.start()
        expect(.case)
        expectIdentifier("the case's name")
        if isPunctuator(.openParenthesis, at: position) {
            parenthesizedList(.field, as: .payloadFields, allowsEmpty: false)
        }
        builder.finish(marker, as: .enumCase)
    }

    /// FunctionDeclaration : `func` Identifier TypeParameters? Parameters `->` TypeSpec FunctionBlock
    private mutating func functionDeclaration() {
        expectIdentifier("the function's name")
        if isPunctuator(.lessThan, at: position) { typeParameters() }
        parameters()
        expect(.arrow)
        typeSpec()
        functionBlock()
    }

    /// FunctionBlock : `{` LinesOf(FunctionItem)? `}`
    mutating func functionBlock() {
        bracedLines(.functionItems, as: .functionBlock)
    }

    /// FunctionItem : Clause | Example | Says | GenRegion[Function] | Statement[Func]
    mutating func functionItem() {
        switch keyword(position) {
        case .uses?, .may?, .must?, .never?, .needs?, .limits?: clause()
        case .example?: example()
        case .says?: textMember(.says)
        case .gen?: genRegion(function: true)
        default: statement(.function)
        }
    }

    /// Whether the token at `index` starts a FunctionItem that is not a statement.
    func isFunctionItemKeyword(_ index: Int) -> Bool {
        switch keyword(index) {
        case .uses?, .may?, .must?, .never?, .needs?, .limits?, .example?, .says?, .gen?: true
        default: false
        }
    }

    /// PromptDeclaration : `prompt` Identifier Parameters `->` TypeSpec MemberBlock
    private mutating func promptDeclaration() {
        expectIdentifier("the prompt's name, such as `summarise`")
        parameters()
        expect(.arrow)
        typeSpec()
        memberBlock()
    }

    /// EndpointDeclaration : `endpoint` Identifier Parameters `->` TypeSpec PropertyBlock
    private mutating func endpointDeclaration() {
        expectIdentifier("the endpoint's name")
        parameters()
        expect(.arrow)
        typeSpec()
        propertyBlock()
    }

    /// AppDeclaration : `app` TypeName MemberBlock
    private mutating func appDeclaration() {
        expectTypeName("the app's name, such as `Shop`")
        memberBlock()
    }

    /// PackageDeclaration : `package` StringLiteral MemberBlock
    private mutating func packageDeclaration() {
        expectKind(.stringLiteral, "the package's name, a string")
        memberBlock()
    }

    /// TestDeclaration : `test` StringLiteral Block[Test]
    private mutating func testDeclaration() {
        expectKind(.stringLiteral, "the test's name, a string")
        block(.test)
    }
}
