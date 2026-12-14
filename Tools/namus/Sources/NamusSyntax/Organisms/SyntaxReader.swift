/// Reads the tokens of one file into a syntax tree (spec chapter 5), by recursive descent: one method for each
/// production, named for it, in the extensions of this type.
///
/// The reader never backtracks and never stops. When it can't accept a token it reports the code the steps of 5.12
/// give, then reads on: inside an item as if the missing token were there, and in a list of items by skipping what
/// is left of a broken item, up to the line end or the bracket that ends it, into an ``SyntaxKind/error`` node.
/// After an error it reports nothing more until a list of lines reaches such a point, so one mistake gives one
/// error.
///
/// Nesting that brackets don't bound, such as chained conditionals, `else if` and type arguments, is read with
/// loops, so the reader's depth is bounded by the 64 brackets a file may have open (4.13).
struct SyntaxReader {
    /// The contexts of 5.1, which change what a statement may be.
    enum Context: Equatable {
        /// `[View]`: what is drawn.
        case view
        /// `[Action]`: changes of state and effects.
        case action
        /// `[Func]`: a value computed.
        case function
        /// `[Test]`: a screen driven and checked.
        case test
    }

    /// A list whose items stand one per line (3.3, `LinesOf`).
    enum LineList: Equatable {
        /// The declarations of the file.
        case declarations
        /// A member block.
        case members
        /// A property block.
        case properties
        /// The fields of a record.
        case fields
        /// The cases of an enumeration.
        case cases
        /// A function block.
        case functionItems
        /// The block of an alert.
        case alertItems
        /// The block of an example.
        case exampleItems
        /// A block of statements in a context.
        case statements(Context)
        /// The block of a view call.
        case callItems
        /// The arms of a `match`.
        case arms(Context)
        /// The statements of a match arm, which no brace holds.
        case armStatements(Context)
    }

    /// What a name token is to the grammar (4.9, 4.10).
    enum NameClass: Equatable {
        /// Not a name.
        case none
        /// An UpperName: a TypeName.
        case typeName
        /// A LowerName that is neither a hard keyword nor a reserved word.
        case identifier
        /// A hard keyword (4.10.1).
        case hardKeyword
        /// A reserved word (4.10.3).
        case reserved
    }

    /// The file and its tokens.
    let lexed: LexedFile
    /// The file's tokens.
    let tokens: [Token]
    /// What each token is, when it is a name.
    private let classes: [NameClass]
    /// The keyword each lowercase name spells, which only some positions take as one.
    private let spellings: [Keyword?]
    /// The number of brackets open before each token: a list's closing `}` and its line ends have the depth of
    /// its items.
    let depth: [Int]
    /// The index of the first token the reader doesn't read: the unread rest after a lexical error, or the end of
    /// the file. Reaching it is no syntax error when the lexer stopped (4.6).
    let limit: Int
    /// The index of the next token to read.
    var position = 0
    /// The tree read so far.
    var builder = SyntaxTreeBuilder()
    /// The errors reported, in the order found.
    var errors: [SyntaxTree.ReadingError] = []
    /// Whether an error was reported that no list has recovered from yet. Errors found meanwhile aren't reported.
    var isRecovering = false
    /// The index of a token where a production that was tried could have taken an Identifier (5.12, step 4).
    var identifierProbe = -1
    /// The lists being read, the innermost last.
    var lists: [LineList] = []

    init(_ lexed: LexedFile) {
        self.lexed = lexed
        let tokens = lexed.tokens
        self.tokens = tokens
        if tokens.count >= 2, tokens[tokens.count - 2].kind == .unread {
            limit = tokens.count - 2
        } else {
            limit = tokens.count - 1
        }
        var classes: [NameClass] = []
        var spellings: [Keyword?] = []
        var depth: [Int] = []
        classes.reserveCapacity(tokens.count)
        spellings.reserveCapacity(tokens.count)
        depth.reserveCapacity(tokens.count)
        var open = 0
        for token in tokens {
            depth.append(open)
            let (nameClass, spelling) = Self.classify(token, in: lexed.source.bytes)
            classes.append(nameClass)
            spellings.append(spelling)
            switch token.kind {
            case .punctuator(.openParenthesis), .punctuator(.openBracket), .punctuator(.openBrace):
                open += 1
            case .punctuator(.closeParenthesis), .punctuator(.closeBracket), .punctuator(.closeBrace):
                open = max(0, open - 1)
            default:
                break
            }
        }
        self.classes = classes
        self.spellings = spellings
        self.depth = depth
    }

    /// What `token` is when it is a name, and the keyword a lowercase name spells.
    private static func classify(_ token: Token, in bytes: [UInt8]) -> (NameClass, Keyword?) {
        guard token.kind == .name else { return (.none, nil) }
        if ASCII.isUppercaseLetter(bytes[token.range.lowerBound]) { return (.typeName, nil) }
        let text = String(decoding: bytes[token.range], as: UTF8.self)
        let keyword = Keyword(rawValue: text)
        if Keyword.reservedWords.contains(text) { return (.reserved, keyword) }
        return (keyword?.isHard == true ? .hardKeyword : .identifier, keyword)
    }

    /// The most brackets open at once anywhere in the tokens.
    var deepestNesting: Int { depth.max() ?? 0 }

    /// The tree of the whole file, read by a copy of this reader.
    func reading() -> SyntaxTree {
        var reader = self
        return reader.read()
    }

    /// Reads the whole file, and gives the tree.
    mutating func read() -> SyntaxTree {
        file()
        while position < tokens.count {
            builder.add(token: position)
            position += 1
        }
        return builder.build(as: .file, lexed: lexed, errors: errors)
    }
}

// MARK: - Tokens

extension SyntaxReader {
    /// The punctuator at `index`, or nil when it is something else or past the tokens read.
    func punctuator(_ index: Int) -> Punctuator? {
        guard index < limit, case .punctuator(let punctuator) = tokens[index].kind else { return nil }
        return punctuator
    }

    /// Whether the token at `index` is `punctuator`.
    func isPunctuator(_ punctuator: Punctuator, at index: Int) -> Bool {
        self.punctuator(index) == punctuator
    }

    /// Whether the token at `index` is a NEWLINE.
    func isNewline(_ index: Int) -> Bool {
        index < limit && tokens[index].kind == .newline
    }

    /// Whether the token at `index` is of `kind`.
    func isKind(_ kind: Token.Kind, at index: Int) -> Bool {
        index < limit && tokens[index].kind == kind
    }

    /// Whether the token at `index` is a lowercase name spelled as `keyword`, wherever the grammar takes it.
    func isKeyword(_ keyword: Keyword, at index: Int) -> Bool {
        index < limit && spellings[index] == keyword
    }

    /// The keyword a lowercase name at `index` spells.
    func keyword(_ index: Int) -> Keyword? {
        index < limit ? spellings[index] : nil
    }

    /// What the token at `index` is, when it is a name.
    func nameClass(_ index: Int) -> NameClass {
        index < limit ? classes[index] : .none
    }

    /// Whether the token at `index` is an Identifier: a LowerName that is no hard keyword or reserved word.
    func isIdentifier(_ index: Int) -> Bool { nameClass(index) == .identifier }

    /// Whether the token at `index` is a TypeName.
    func isTypeName(_ index: Int) -> Bool { nameClass(index) == .typeName }

    /// Whether the token at `index` is a name that starts with a lowercase letter, keywords included: a CaseName.
    func isLowerName(_ index: Int) -> Bool {
        let name = nameClass(index)
        return name == .identifier || name == .hardKeyword || name == .reserved
    }

    /// Whether the token at `index` is a name of any kind.
    func isName(_ index: Int) -> Bool { nameClass(index) != .none }

    /// Whether the token at `index` is a Literal (5.9).
    func isLiteral(_ index: Int) -> Bool {
        guard index < limit else { return false }
        switch tokens[index].kind {
        case .integerLiteral, .decimalLiteral, .durationLiteral, .stringLiteral, .blockStringLiteral: return true
        case .name: return [.true, .false, .null].contains(spellings[index])
        default: return false
        }
    }

    /// Whether the token at `index` is a binary operator (5.9).
    func isBinaryOperator(_ index: Int) -> Bool {
        guard let punctuator = punctuator(index) else { return false }
        switch punctuator {
        case .doubleBar, .doubleAmpersand, .doubleEquals, .notEquals, .lessThan, .lessThanOrEquals, .greaterThan,
             .greaterThanOrEquals, .plus, .minus, .asterisk, .slash, .percent, .doubleQuestionMark:
            return true
        default:
            return false
        }
    }

    /// Whether a NEWLINE comes directly before the token at `index`.
    func startsLine(_ index: Int) -> Bool {
        index > 0 && index - 1 < limit && tokens[index - 1].kind == .newline
    }

    /// The source text of the token at `index`.
    func text(_ index: Int) -> String {
        String(decoding: lexed.source.bytes[tokens[index].range], as: UTF8.self)
    }

    /// The token at `index` as a message names it.
    func described(_ index: Int) -> String {
        guard index < limit else { return "the end of the file" }
        switch tokens[index].kind {
        case .name, .punctuator, .integerLiteral, .decimalLiteral, .durationLiteral: return "`\(text(index))`"
        case .stringLiteral: return "a string"
        case .blockStringLiteral: return "a block string"
        case .generatedCodeHash: return "a generated-code hash"
        case .newline: return "a line end"
        case .unread, .endOfFile: return "the end of the file"
        }
    }

    /// The word or token at `index` as a diagnostic's `found` gives it, or nil for a line end or the file's end.
    func found(_ index: Int) -> String? {
        guard index < limit, tokens[index].kind != .newline else { return nil }
        return text(index)
    }

    /// The bytes from the start of the token at `first` to the end of the token at `last`.
    func range(from first: Int, to last: Int) -> Range<Int> {
        tokens[first].range.lowerBound..<tokens[max(first, last)].range.upperBound
    }
}

// MARK: - Reading

extension SyntaxReader {
    /// Adds the next token to the tree and moves past it. Past the tokens read, it does nothing.
    mutating func advance() {
        guard position < limit else { return }
        builder.add(token: position)
        position += 1
    }

    /// Reads `punctuator` if it is next.
    @discardableResult
    mutating func eat(_ punctuator: Punctuator) -> Bool {
        guard isPunctuator(punctuator, at: position) else { return false }
        advance()
        return true
    }

    /// Reads a name spelled as `keyword` if it is next.
    @discardableResult
    mutating func eat(_ keyword: Keyword) -> Bool {
        guard isKeyword(keyword, at: position) else { return false }
        advance()
        return true
    }

    /// Reads `punctuator`, or reports that it was expected.
    @discardableResult
    mutating func expect(_ punctuator: Punctuator) -> Bool {
        if eat(punctuator) { return true }
        unexpected(expected: "`\(punctuator.rawValue)`")
        return false
    }

    /// Reads a name spelled as `keyword`, or reports that it was expected.
    @discardableResult
    mutating func expect(_ keyword: Keyword) -> Bool {
        if eat(keyword) { return true }
        unexpected(expected: "`\(keyword.rawValue)`")
        return false
    }

    /// Reads an Identifier, or reports that `what` was expected there. A name of another kind in its place, such
    /// as a keyword, is read all the same, so what follows it reads as it would after a name.
    @discardableResult
    mutating func expectIdentifier(_ what: String) -> Bool {
        if isIdentifier(position) {
            advance()
            return true
        }
        unexpected(expected: what, identifierOK: true)
        if isName(position) { advance() }
        return false
    }

    /// Reads a TypeName, or reports that `what` was expected there. A name of another kind in its place is read
    /// all the same.
    @discardableResult
    mutating func expectTypeName(_ what: String) -> Bool {
        if isTypeName(position) {
            advance()
            return true
        }
        unexpected(expected: what)
        if isName(position) { advance() }
        return false
    }

    /// Reads a token of `kind`, or reports that `what` was expected there.
    @discardableResult
    mutating func expectKind(_ kind: Token.Kind, _ what: String) -> Bool {
        if isKind(kind, at: position) {
            advance()
            return true
        }
        unexpected(expected: what)
        return false
    }

    /// Records that a production tried at the next token could have taken an Identifier there.
    mutating func probeIdentifier() {
        identifierProbe = position
    }
}
