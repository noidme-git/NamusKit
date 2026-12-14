// Views (spec 5.6), picked by the start table of 5.11 for `[View]`.

extension SyntaxReader {
    /// Statement[View], as the start table of 5.11 picks it. In the block of a view call, `slot` and `on` followed
    /// by an Identifier start a SlotFill and an OnHandler (CallItem); anywhere else they are N1030.
    mutating func viewStatement(inCallBlock: Bool) {
        let first = position
        if lineStartCode(first) != nil {
            unexpected(at: first, expected: "a view", itemStart: true)
        } else if isControlStart(first) {
            controlStatement(.view)
        } else if isTypeName(first) || (isIdentifier(first) && isPunctuator(.dot, at: first + 1)) {
            viewCall()
        } else if isKeyword(.slot, at: first) || isKeyword(.on, at: first), isIdentifier(first + 1) {
            if !inCallBlock {
                unexpected(at: first, expected: "a view: \(described(first)) with a name stands only in the block "
                    + "of a component call")
            } else if isKeyword(.slot, at: first) {
                slotFill()
            } else {
                onHandler()
            }
        } else if isIdentifier(first) {
            slotPlacement()
        } else {
            unexpected(at: first, expected: "a view", itemStart: true, identifierOK: true)
        }
    }

    /// CallItem : Statement[View] | SlotFill | OnHandler
    mutating func callItem() {
        viewStatement(inCallBlock: true)
    }

    /// ViewCall : Callee Arguments? CallBlock? Modifier*. A call with neither arguments nor a block is N1043,
    /// found at the token after the callee.
    mutating func viewCall() {
        let marker = builder.start()
        let first = position
        guard callee() else {
            builder.finish(marker, as: .viewCall)
            return
        }
        let afterCallee = position
        if isPunctuator(.openParenthesis, at: position) {
            arguments()
        }
        if isPunctuator(.openBrace, at: position) {
            bracedLines(.callItems, as: .callBlock)
        }
        if position == afterCallee {
            let name = text(afterCallee - 1)
            report(.missingArguments, range(from: first, to: afterCallee - 1), detectedAt: afterCallee, rule: "5.6",
                   message: "A component call needs arguments or a block: write `\(name)()`.")
        }
        while isPunctuator(.dot, at: position) || (isNewline(position) && isPunctuator(.dot, at: position + 1)) {
            modifier()
        }
        builder.finish(marker, as: .viewCall)
    }

    /// Callee : ( Identifier `.` )* TypeName. Gives whether it read one.
    private mutating func callee() -> Bool {
        let marker = builder.start()
        defer { builder.finish(marker, as: .callee) }
        while true {
            if isTypeName(position) {
                advance()
                return true
            }
            guard isIdentifier(position) else {
                unexpected(expected: "a component's name, such as `Text`", identifierOK: true)
                return false
            }
            let name = position
            advance()
            if eat(.dot) { continue }
            strayModifier(dot: name - 1, after: position)
            return false
        }
    }

    /// A lowercase name after the `.` of a callee and followed by any token but `.` (5.11, A17): N1038 with the
    /// span of the `.`, found at the token after the name. When that token is a line end before a line that step 1
    /// of 5.12 looks at, step 1 gives its code first.
    private mutating func strayModifier(dot: Int, after: Int) {
        if isNewline(after), after + 1 < limit, lineStartCode(after + 1) != nil {
            unexpected(at: after, expected: "a component's name")
        } else {
            report(.strayModifier, tokens[dot].range, detectedAt: after, rule: "5.11", found: ".",
                   message: "`\(text(dot + 1))` after `.` is no component, and a modifier follows only a component "
                    + "call. A slot is drawn by its name alone.")
        }
    }

    /// Modifier : NEWLINE? `.` Identifier Arguments
    private mutating func modifier() {
        let marker = builder.start()
        if isNewline(position) { advance() }
        advance()
        expectIdentifier("a modifier's name, such as `padding`")
        arguments()
        builder.finish(marker, as: .modifier)
    }

    /// SlotPlacement : Identifier Arguments?
    mutating func slotPlacement() {
        let marker = builder.start()
        advance()
        if isPunctuator(.openParenthesis, at: position) {
            arguments()
        }
        builder.finish(marker, as: .slotPlacement)
    }

    /// SlotFill : `slot` Identifier PayloadNames? Block[View]
    private mutating func slotFill() {
        let marker = builder.start()
        advance()
        advance()
        if isPunctuator(.openParenthesis, at: position) {
            parenthesizedList(.name, as: .payloadNames, allowsEmpty: false)
        }
        block(.view)
        builder.finish(marker, as: .slotFill)
    }
}
