// Members (spec 5.4), picked by the start table of 5.11.

extension SyntaxReader {
    /// MemberBlock : `{` LinesOf(Member)? `}`
    mutating func memberBlock() {
        bracedLines(.members, as: .memberBlock)
    }

    /// PropertyBlock : `{` LinesOf(Property)? `}`
    mutating func propertyBlock() {
        bracedLines(.properties, as: .propertyBlock)
    }

    /// Member, as the start table of 5.11 picks it from at most two tokens: the first row that matches applies.
    mutating func member() {
        let first = position
        let second = position + 1
        if lineStartCode(first) != nil {
            unexpected(at: first, expected: "a member", itemStart: true)
            return
        }
        if isKeyword(.body, at: first), isPunctuator(.openBrace, at: second) {
            bodyBlock()
            return
        }
        if isMemberKeyword(first), let keyword = keyword(first), memberKeyword(keyword, takes: second) {
            keywordMember(keyword)
            return
        }
        if isIdentifier(first) {
            identifierMember(second: second)
            return
        }
        if isTypeName(first) {
            viewCall()
        } else if isControlStart(first) {
            controlStatement(.view)
        } else {
            unexpected(at: first, expected: "a member", itemStart: true, identifierOK: true)
        }
    }

    /// The Identifier `body` and `{` at the start of a member (the member table of 5.11): N1051, with the span of
    /// `body`, found at the `{`, since a root view is written bare (5.4). The word is skipped and its block is read as
    /// the views it holds, so reading goes on after it. Once the block's `}` is read, the error gets the fix that
    /// unwraps the block, where ``BodyBlockFix`` finds it certain.
    private mutating func bodyBlock() {
        let word = position
        let index = errors.count
        report(.bodyBlock, tokens[word].range, detectedAt: word + 1, rule: "5.4", found: text(word),
               message: "A root view is written bare, without `body { }`. Write the views of the block directly "
                + "among the members, one level out.")
        let reported = errors.count > index
        let marker = builder.start()
        advance()
        builder.finish(marker, as: .error)
        guard let close = block(.view), reported,
              let fix = BodyBlockFix.fix(in: lexed.source, word: tokens[word], open: tokens[word + 1],
                                         close: tokens[close]) else { return }
        attach(fix, toErrorAt: index)
    }

    /// The rows of the member table for an Identifier: by the token after it.
    private mutating func identifierMember(second: Int) {
        if isPunctuator(.colon, at: second) {
            property()
        } else if isPunctuator(.openParenthesis, at: second) || isNewline(second)
                    || isPunctuator(.closeBrace, at: second) || second >= limit {
            slotPlacement()
        } else if isPunctuator(.dot, at: second) {
            viewCall()
        } else if !isMemberKeyword(position), isIdentifier(second) || isKind(.stringLiteral, at: second) {
            entry()
        } else {
            unexpected(at: second, expected: expectedAfter(position), identifierOK: !isMemberKeyword(position))
        }
    }

    /// What a member that starts with the Identifier at `index` expects next, when the token after it fits no row.
    private func expectedAfter(_ index: Int) -> String {
        let word = described(index)
        guard isMemberKeyword(index), let next = keyword(index).flatMap(memberKeywordNext) else {
            return "`:` and a value after \(word)"
        }
        return switch next {
        case .name: "a name after \(word)"
        case .string, .text: "a string after \(word)"
        case .brace: "`{` after \(word)"
        case .hash: "a generated-code hash after \(word)"
        case .stateKeyword: "`state` after \(word)"
        }
    }

    /// Whether the token at `index` is a MemberKeyword: an Identifier that the keyword table puts at the start of a
    /// member (4.10.2).
    func isMemberKeyword(_ index: Int) -> Bool {
        isIdentifier(index) && keyword(index)?.positions.contains(.memberStart) == true
    }

    /// What the production a member keyword starts takes next.
    private enum Next {
        case name, string, text, brace, hash, stateKeyword
    }

    /// What the production `keyword` starts takes next, by the start table of 5.11, or nil for a word that starts no
    /// member. Which words start a member is the keyword table's (``isMemberKeyword(_:)``); each has a row here, as
    /// `ParserKeywordTests` checks.
    private func memberKeywordNext(_ keyword: Keyword) -> Next? {
        switch keyword {
        case .state, .derived, .source, .event, .action, .on, .alert, .uses, .may, .must, .never, .needs, .limits:
            .name
        case .preview, .example: .string
        case .says, .instructions, .asks: .text
        case .toolbar, .bottom: .brace
        case .gen: .hash
        case .persist: .stateKeyword
        default: nil
        }
    }

    /// Whether `keyword` starts a member when the token at `index` follows it (the table's fifth row): a name, a
    /// reserved word or a hard keyword after most; a string, a block, a hash or `state` after the others.
    private func memberKeyword(_ keyword: Keyword, takes index: Int) -> Bool {
        switch memberKeywordNext(keyword) {
        case .name?: isName(index)
        case .string?: isKind(.stringLiteral, at: index)
        case .text?: isKind(.stringLiteral, at: index) || isKind(.blockStringLiteral, at: index)
        case .brace?: isPunctuator(.openBrace, at: index)
        case .hash?: isKind(.generatedCodeHash, at: index)
        case .stateKeyword?: isKeyword(.state, at: index)
        case nil: false
        }
    }

    /// The member a member keyword starts.
    private mutating func keywordMember(_ keyword: Keyword) {
        switch keyword {
        case .state, .persist: stateMember()
        case .derived: derivedMember()
        case .source: sourceMember()
        case .event: eventMember()
        case .action: actionMember()
        case .on: onHandler()
        case .alert: alertMember()
        case .uses, .may, .must, .never, .needs, .limits: clause()
        case .preview: previewMember()
        case .example: example()
        case .says: textMember(.says)
        case .instructions, .asks: textMember(.promptText)
        case .gen: genRegion(function: false)
        default: regionMember()
        }
    }

    /// Property : Identifier `:` PropertyValue
    mutating func property() {
        let marker = builder.start()
        expectIdentifier("a property's name")
        expect(.colon)
        propertyValue()
        builder.finish(marker, as: .property)
    }

    /// PropertyValue : BindingReference | Expression
    private mutating func propertyValue() {
        if isPunctuator(.dollar, at: position) {
            bindingReference()
        } else {
            expression()
        }
    }

    /// StateMember : `persist`? `state` Identifier `:` TypeSpec `=` Expression
    private mutating func stateMember() {
        let marker = builder.start()
        eat(.persist)
        advance()
        typedMemberRest("the state's name")
        builder.finish(marker, as: .stateMember)
    }

    /// DerivedMember : `derived` Identifier `:` TypeSpec `=` Expression
    private mutating func derivedMember() {
        let marker = builder.start()
        advance()
        typedMemberRest("the derived value's name")
        builder.finish(marker, as: .derivedMember)
    }

    /// SourceMember : `source` Identifier ( `:` TypeSpec )? `=` Expression. The type may be left out, since the
    /// source's endpoint gives it (8.8.6).
    private mutating func sourceMember() {
        let marker = builder.start()
        advance()
        expectIdentifier("the source's name")
        if eat(.colon) {
            typeSpec()
            expect(.equals)
        } else if !eat(.equals) {
            unexpected(expected: "`=` and what the source loads, or `:` and its type")
        }
        expression()
        builder.finish(marker, as: .sourceMember)
    }

    /// Identifier `:` TypeSpec `=` Expression, after the member's keyword.
    private mutating func typedMemberRest(_ name: String) {
        expectIdentifier(name)
        expect(.colon)
        typeSpec()
        expect(.equals)
        expression()
    }

    /// EventMember : `event` Identifier Parameters
    private mutating func eventMember() {
        let marker = builder.start()
        advance()
        expectIdentifier("the event's name")
        parameters()
        builder.finish(marker, as: .eventMember)
    }

    /// ActionMember : `action` Identifier Parameters Block[Action]
    private mutating func actionMember() {
        let marker = builder.start()
        advance()
        expectIdentifier("the action's name")
        parameters()
        block(.action)
        builder.finish(marker, as: .actionMember)
    }

    /// OnHandler : `on` Identifier PayloadNames? Block[Action]
    mutating func onHandler() {
        let marker = builder.start()
        advance()
        expectIdentifier("the event's name")
        if isPunctuator(.openParenthesis, at: position) {
            parenthesizedList(.name, as: .payloadNames, allowsEmpty: false)
        }
        block(.action)
        builder.finish(marker, as: .onHandler)
    }

    /// AlertMember : `alert` Identifier `{` LinesOf(AlertItem)? `}`
    private mutating func alertMember() {
        let marker = builder.start()
        advance()
        expectIdentifier("the alert's name")
        bracedLines(.alertItems, as: .alertBlock)
        builder.finish(marker, as: .alertMember)
    }

    /// AlertItem : Property | AlertButton
    mutating func alertItem() {
        if isKeyword(.button, at: position), !isPunctuator(.colon, at: position + 1) {
            alertButton()
        } else {
            property()
        }
    }

    /// AlertButton : `button` StringLiteral ( `role` `.` Identifier )? Block[Action]?
    private mutating func alertButton() {
        let marker = builder.start()
        advance()
        expectKind(.stringLiteral, "the button's title, a string")
        if eat(.role) {
            expect(.dot)
            expectIdentifier("the button's role, such as `destructive`")
        }
        if isPunctuator(.openBrace, at: position) {
            block(.action)
        }
        builder.finish(marker, as: .alertButton)
    }

    /// RegionMember : Region Block[View]
    private mutating func regionMember() {
        let marker = builder.start()
        advance()
        block(.view)
        builder.finish(marker, as: .regionMember)
    }

    /// PreviewMember : `preview` StringLiteral Block[View]
    private mutating func previewMember() {
        let marker = builder.start()
        advance()
        advance()
        block(.view)
        builder.finish(marker, as: .previewMember)
    }

    /// Entry : EntryWord EntryName PropertyBlock
    private mutating func entry() {
        let marker = builder.start()
        advance()
        advance()
        propertyBlock()
        builder.finish(marker, as: .entry)
    }
}
