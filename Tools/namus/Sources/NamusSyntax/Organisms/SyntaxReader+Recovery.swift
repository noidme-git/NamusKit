// Errors and lists: the steps of 5.12, and reading and recovering in the lists of chapter 5.

// MARK: - Errors (5.12)

extension SyntaxReader {
    /// Reports `code` with the span `range`, found at the token at `detectedAt`, unless an error is being
    /// recovered from, or it is the error reported last. A token at the end of what the lexer read finds nothing,
    /// since the lexer's error comes there.
    ///
    /// An error found by looking through a line end (5.12, step 1) is about the token that starts the next line.
    /// When that line end ends the item, its list recovers there, and the item that starts the next line finds the
    /// same error again. It is one mistake, so it is recorded once, where it was found first. Nothing is reported
    /// between the two finds, since the reader is recovering up to that line end, so the error reported last is the
    /// only one to compare with.
    mutating func report(_ code: DiagnosticCode, _ range: Range<Int>, detectedAt index: Int, rule: String,
                         found: String? = nil, message: String) {
        defer { isRecovering = true }
        guard !isRecovering, index < limit || lexed.stop == nil else { return }
        let location = Diagnostic.Location.span(lexed.source.span(range))
        if let last = errors.last?.diagnostic, last.code == code, last.location == location { return }
        let point = index < tokens.count ? tokens[index].range.lowerBound : lexed.source.bytes.count
        let diagnostic = Diagnostic(code, file: lexed.source.path, at: location, rule: rule, found: found,
                                    message: message)
        errors.append(SyntaxTree.ReadingError(diagnostic: diagnostic, detectionPoint: point))
    }

    /// Reports the token at `index`, which the reader can't accept, with the code the steps of 5.12 give.
    ///
    /// - Parameters:
    ///   - expected: What the reader could have accepted, for the message.
    ///   - itemStart: Whether the token starts a member or a statement, where the start tables' first rows apply
    ///     whether or not it starts a line.
    ///   - startsItem: Whether a complete item ends just before the token, on its line, and the token can start
    ///     another item of the same list (step 3).
    ///   - identifierOK: Whether an Identifier could stand at the token (step 4).
    mutating func unexpected(at index: Int? = nil, expected: String, itemStart: Bool = false,
                             startsItem: Bool = false, identifierOK: Bool = false) {
        let index = index ?? position
        guard index < limit else {
            let end = lexed.source.bytes.count
            report(.unexpectedToken, end..<end, detectedAt: index, rule: "5.12",
                   message: "Expected \(expected), but the file ends here.")
            return
        }
        if isNewline(index), index + 1 < limit, let code = lineStartCode(index + 1) {
            reportLineStart(code, at: index + 1, detectedAt: index)
        } else if itemStart || startsLine(index), let code = lineStartCode(index) {
            reportLineStart(code, at: index, detectedAt: index)
        } else if startsItem {
            report(.missingLineBreak, tokens[index].range, detectedAt: index, rule: "5.12", found: found(index),
                   message: "Two items on one line: \(described(index)) starts another. Put each on its own line.")
        } else if nameClass(index) == .reserved {
            report(.reservedWord, tokens[index].range, detectedAt: index, rule: "4.10.3", found: found(index),
                   message: "\(described(index)) is a reserved word, kept for a later version of the language. "
                    + "Expected \(expected).")
        } else if nameClass(index) == .hardKeyword, identifierOK || identifierProbe == index {
            report(.keywordAsName, tokens[index].range, detectedAt: index, rule: "4.10.1", found: found(index),
                   message: "\(described(index)) is a keyword, so it is never a name. Expected \(expected).")
        } else {
            report(.unexpectedToken, tokens[index].range, detectedAt: index, rule: "5.12", found: found(index),
                   message: "Expected \(expected), found \(described(index)).")
        }
    }

    /// The code for a line that starts with the token at `index`, when 5.12 gives one: N1032 for `{`, `else`,
    /// `catch` or `finally`; N1038 for `.` in a view or a member block and N1031 elsewhere; N1031 for a binary
    /// operator, `?` or `:`.
    func lineStartCode(_ index: Int) -> DiagnosticCode? {
        if isPunctuator(.openBrace, at: index) { return .keywordOnNewLine }
        if let keyword = keyword(index), [.else, .catch, .finally].contains(keyword) { return .keywordOnNewLine }
        if isPunctuator(.dot, at: index) { return dotStartsModifier ? .strayModifier : .lineStart }
        if isBinaryOperator(index) || isPunctuator(.questionMark, at: index) || isPunctuator(.colon, at: index) {
            return .lineStart
        }
        return nil
    }

    /// Whether the innermost list is a view block or a member block, where a stray `.` line is N1038.
    var dotStartsModifier: Bool {
        switch lists.last {
        case .members?, .callItems?, .statements(.view)?, .arms(.view)?, .armStatements(.view)?: true
        default: false
        }
    }

    /// Reports `code`, one of the codes for a token that starts a line, at the token at `index`.
    private mutating func reportLineStart(_ code: DiagnosticCode, at index: Int, detectedAt point: Int) {
        let token = described(index)
        let message = switch code {
        case .keywordOnNewLine: "\(token) starts a line. Join it to the end of the line before."
        case .strayModifier: "A line starts with `.`, but no component call comes before it. A modifier follows "
            + "a component call."
        default: "A line starts with \(token). Put it at the end of the line before."
        }
        report(code, tokens[index].range, detectedAt: point, rule: "5.12", found: found(index), message: message)
    }

    /// Gives the error recorded at `index` in ``errors`` the fix `fix`, which was found after the error was
    /// reported, once the rest of what the error is about had been read.
    mutating func attach(_ fix: Diagnostic.Fix, toErrorAt index: Int) {
        let error = errors[index]
        errors[index] = SyntaxTree.ReadingError(diagnostic: error.diagnostic.fixed(by: fix),
                                                detectionPoint: error.detectionPoint)
    }
}

// MARK: - Lists

extension SyntaxReader {
    /// Reads `{`, the items of `list` one per line, and `}`, as a node of `kind`. With `required`, the list has
    /// at least one item. Gives the index of the `}` that ends the list, or nil when reading found none.
    @discardableResult
    mutating func bracedLines(_ list: LineList, as kind: SyntaxKind, required: Bool = false) -> Int? {
        if isNewline(position), isPunctuator(.openBrace, at: position + 1) {
            // N1032 at the `{` (5.12, step 1); the block is read as if it were on the line before.
            unexpected(expected: "`{`")
            advance()
        }
        guard isPunctuator(.openBrace, at: position) else {
            unexpected(expected: "`{`")
            return nil
        }
        let marker = builder.start()
        let inner = depth[position] + 1
        advance()
        lists.append(list)
        lines(list, inner: inner, required: required)
        lists.removeLast()
        var close: Int?
        if isPunctuator(.closeBrace, at: position), depth[position] == inner {
            close = position
            advance()
            isRecovering = false
        } else {
            unexpected(expected: "`}`")
        }
        builder.finish(marker, as: kind)
        return close
    }

    /// Reads the items of `list`, one per line (3.3, `LinesOf`), up to the `}` at depth `inner` or the end.
    mutating func lines(_ list: LineList, inner: Int, required: Bool) {
        if required, atEndOfLines(inner) {
            unexpected(expected: itemDescription(list))
        }
        while !atEndOfLines(inner) {
            let start = position
            item(list)
            if isNewline(position), depth[position] == inner {
                advance()
                isRecovering = false
                continue
            }
            if atEndOfLines(inner) { break }
            let next = position
            let startsItem = position > start && canStart(list, at: next)
            unexpected(at: next, expected: "a line end after \(itemDescription(list))", startsItem: startsItem)
            if startsItem { continue }
            skipItem(inner: inner)
        }
    }

    /// Whether the reader is at the `}` at depth `inner`, or past the tokens it reads.
    func atEndOfLines(_ inner: Int) -> Bool {
        position >= limit || (isPunctuator(.closeBrace, at: position) && depth[position] == inner)
    }

    /// Skips the rest of a broken item into an error node: up to the line end or the `}` of the list whose items
    /// are at depth `inner`, or the end.
    mutating func skipItem(inner: Int) {
        let marker = builder.start()
        while position < limit {
            if depth[position] == inner, isNewline(position) || isPunctuator(.closeBrace, at: position) { break }
            advance()
        }
        builder.finish(marker, as: .error)
    }

    /// Skips to the closing bracket whose list's items are at depth `inner`, into an error node.
    mutating func skipToClose(_ close: Punctuator, inner: Int) {
        let marker = builder.start()
        while position < limit, !(isPunctuator(close, at: position) && depth[position] == inner) {
            advance()
        }
        builder.finish(marker, as: .error)
    }

    /// An item of a list in parentheses.
    enum ParenthesizedItem {
        /// A Parameter.
        case parameter
        /// A Field, of an enumeration case's payload.
        case field
        /// An Identifier, as in PayloadNames and PatternNames.
        case name
        /// An Argument.
        case argument
        /// A Type, of a FunctionType.
        case type
    }

    /// Reads `(`, a comma list of items (3.3, `CommaList`), and `)`, as a node of `kind`, or into the node being
    /// read when `kind` is nil. Without `allowsEmpty`, the list has at least one item.
    mutating func parenthesizedList(_ item: ParenthesizedItem, as kind: SyntaxKind?, allowsEmpty: Bool) {
        guard isPunctuator(.openParenthesis, at: position) else {
            unexpected(expected: "`(`")
            return
        }
        let marker = builder.start()
        let inner = depth[position] + 1
        advance()
        if !allowsEmpty, isPunctuator(.closeParenthesis, at: position) {
            unexpected(expected: "at least one item")
        }
        while position < limit, !(isPunctuator(.closeParenthesis, at: position) && depth[position] == inner) {
            switch item {
            case .parameter: parameter()
            case .field: field()
            case .name: expectIdentifier("a name")
            case .argument: argument()
            case .type: type()
            }
            if eat(.comma) { continue }
            if !(isPunctuator(.closeParenthesis, at: position) && depth[position] == inner) {
                unexpected(expected: "`,` or `)`")
                skipToClose(.closeParenthesis, inner: inner)
            }
            break
        }
        close(.closeParenthesis, inner: inner)
        if let kind {
            builder.finish(marker, as: kind)
        }
    }

    /// Reads `close`, the closing bracket of a bracket whose contents are at depth `inner`, after skipping into an
    /// error node whatever comes before it.
    mutating func close(_ close: Punctuator, inner: Int) {
        if !(isPunctuator(close, at: position) && depth[position] == inner) {
            unexpected(expected: "`\(close.rawValue)`")
            skipToClose(close, inner: inner)
        }
        if isPunctuator(close, at: position), depth[position] == inner {
            advance()
        }
    }

    /// Reads one item of `list`.
    private mutating func item(_ list: LineList) {
        switch list {
        case .declarations: declaration()
        case .members: member()
        case .properties: property()
        case .fields: field()
        case .cases: enumCase()
        case .functionItems: functionItem()
        case .alertItems: alertItem()
        case .exampleItems: exampleItem()
        case .statements(let context): statement(context)
        case .callItems: callItem()
        case .arms(let context): matchArm(context)
        case .armStatements(let context): statement(context)
        }
    }

    /// Whether the token at `index` can start an item of `list` (5.12, step 3).
    func canStart(_ list: LineList, at index: Int) -> Bool {
        switch list {
        case .declarations: isDeclarationStart(index)
        case .members: isIdentifier(index) || isTypeName(index) || isControlStart(index)
        case .properties, .fields, .alertItems: isIdentifier(index)
        case .cases, .arms: isKeyword(.case, at: index)
        case .exampleItems: isKeyword(.given, at: index) || isKeyword(.expect, at: index)
        case .functionItems: canStartStatement(.function, at: index) || isFunctionItemKeyword(index)
        case .statements(let context): canStartStatement(context, at: index)
        case .callItems: canStartStatement(.view, at: index)
        case .armStatements(let context): canStartStatement(context, at: index) || isKeyword(.case, at: index)
        }
    }

    /// What an item of `list` is, for a message.
    func itemDescription(_ list: LineList) -> String {
        switch list {
        case .declarations: "a declaration"
        case .members: "a member"
        case .properties, .alertItems: "a property"
        case .fields: "a field"
        case .cases: "a `case`"
        case .functionItems, .statements, .callItems, .armStatements: "a statement"
        case .exampleItems: "`given` or `expect`"
        case .arms: "an arm, `case`"
        }
    }

    /// Whether the token at `index` is `if`, `for` or `match`.
    func isControlStart(_ index: Int) -> Bool {
        isKeyword(.if, at: index) || isKeyword(.for, at: index) || isKeyword(.match, at: index)
    }
}
