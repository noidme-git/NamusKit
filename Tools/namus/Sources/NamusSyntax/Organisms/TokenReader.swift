/// The lexer's reading loop over one file (spec 4.6): it skips ignored text, keeps the bracket stack, turns line ends
/// into NEWLINE tokens (4.7), reads each token by the longest match, and stops at the first lexical error.
struct TokenReader {
    private let source: SourceFile
    private let bytes: [UInt8]
    private var offset = 0
    private var tokens: [Token] = []
    /// The ignored text read since the last token.
    private var trivia: [Trivia] = []
    /// The opening brackets still open, innermost last, with their offsets.
    private var brackets: [(punctuator: Punctuator, offset: Int)] = []
    /// Whether the last token read can end a statement (4.7).
    private var lastEndsStatement = false
    private var valueChecks: [Diagnostic] = []
    private var stop: LexedFile.Stop?

    init(source: SourceFile) {
        self.source = source
        bytes = source.bytes
    }

    /// Reads the whole file, or up to its first lexical error.
    mutating func read() {
        if bytes.count > Lexer.maximumFileBytes {
            let limit = Lexer.maximumFileBytes
            halt(.fileTooLarge, limit..<limit + 1, stopPoint: 0, rule: "4.1",
                 message: "The file is over 65,536 bytes. Split it into smaller files.")
            return
        }
        if let illFormed = UTF8Decoding.firstIllFormedOffset(in: bytes) {
            halt(.invalidEncoding, illFormed..<illFormed + 1, stopPoint: 0, rule: "4.1",
                 message: "The file is not UTF-8 from this byte on. Save it as UTF-8.")
            return
        }
        while offset < bytes.count, stop == nil {
            readNext()
        }
        if stop == nil, let open = brackets.last {
            halt(.unclosedBracket, open.offset..<open.offset + 1, stopPoint: bytes.count, detectionPoint: bytes.count,
                 rule: "4.7", message: "The `\(open.punctuator.rawValue)` is still open at the end of the file. "
                    + "Close it.")
        }
    }

    /// What was read: the tokens before the stop point, the unread rest, and the end of the file.
    func result() -> LexedFile {
        var tokens = tokens
        var trailing = trivia
        if let stop, stop.offset < bytes.count {
            tokens.append(Token(kind: .unread, range: stop.offset..<bytes.count, leadingTrivia: trailing))
            trailing = []
        }
        tokens.append(Token(kind: .endOfFile, range: bytes.count..<bytes.count, leadingTrivia: trailing))
        return LexedFile(source: source, tokens: tokens, stop: stop, valueChecks: valueChecks)
    }

    // MARK: - Ignored text

    private mutating func readNext() {
        switch bytes[offset] {
        case ASCII.space, ASCII.tab:
            let start = offset
            while offset < bytes.count, bytes[offset] == ASCII.space || bytes[offset] == ASCII.tab { offset += 1 }
            trivia.append(Trivia(kind: .whitespace, range: start..<offset))
        case ASCII.lineFeed:
            readLineTerminator(length: 1)
        case ASCII.carriageReturn:
            if offset + 1 < bytes.count, bytes[offset + 1] == ASCII.lineFeed {
                readLineTerminator(length: 2)
            } else {
                halt(.forbiddenCharacter, offset..<offset + 1, rule: "4.1",
                     message: "A carriage return without a line feed after it. End a line with LF, or CR LF.")
            }
        case ASCII.slash where offset + 1 < bytes.count && bytes[offset + 1] == ASCII.slash:
            readComment()
        default:
            readToken()
        }
    }

    /// A line terminator: a NEWLINE token where LineEnd gives one (4.7), and ignored text otherwise.
    private mutating func readLineTerminator(length: Int) {
        let range = offset..<offset + length
        let inParenthesesOrBrackets = brackets.last.map {
            $0.punctuator == .openParenthesis || $0.punctuator == .openBracket
        } ?? false
        if !inParenthesesOrBrackets, lastEndsStatement {
            emit(.newline, range)
        } else {
            trivia.append(Trivia(kind: .lineTerminator, range: range))
            offset = range.upperBound
        }
    }

    /// A comment, to the end of its line (4.8). It holds no forbidden or invisible character (4.2, 4.3).
    private mutating func readComment() {
        let start = offset
        let kind: Trivia.Kind = start + 2 < bytes.count && bytes[start + 2] == ASCII.slash ? .docComment : .lineComment
        var end = start + 2
        while end < bytes.count, bytes[end] != ASCII.lineFeed, bytes[end] != ASCII.carriageReturn {
            let step = UTF8Decoding.step(in: bytes, at: end)
            let scalar = step.scalar ?? 0xFFFD
            if CharacterClasses.isForbidden(scalar) {
                halt(.forbiddenCharacter, end..<end + step.length, stopPoint: start, rule: "4.2",
                     message: "\(CharacterClasses.written(scalar)) is a control, bidi or separator character, which a "
                        + "source file never holds. Remove it.")
                return
            }
            if CharacterClasses.isDefaultIgnorable(scalar) {
                halt(.forbiddenCharacter, end..<end + step.length, stopPoint: start, rule: "4.3",
                     message: "\(CharacterClasses.written(scalar)) is an invisible character, which a comment never "
                        + "holds. Remove it.")
                return
            }
            end += step.length
        }
        trivia.append(Trivia(kind: kind, range: start..<end))
        offset = end
        // A comment is no token, so the check has no `found` (7.1).
        if !Normalization.isNFC(String(decoding: bytes[start..<end], as: UTF8.self)) {
            check(.notNormalized, start..<end, rule: "4.4", message: "The comment is not in Normalization Form C. "
                + "Run `namus fmt`, which rewrites it in NFC.")
        }
    }

    // MARK: - Tokens

    private mutating func readToken() {
        let byte = bytes[offset]
        if refuseSequence() { return }
        if ASCII.isDigit(byte) || (byte == ASCII.dot && offset + 1 < bytes.count && ASCII.isDigit(bytes[offset + 1])) {
            readNumberRun()
            return
        }
        switch byte {
        case _ where ASCII.isLetter(byte), ASCII.underscore:
            readName()
        case ASCII.quote:
            readStringLiteral()
        case ASCII.atSign:
            readGeneratedCodeHash()
        case 0x00..<0x20, 0x7F:
            halt(.forbiddenCharacter, offset..<offset + 1, rule: "4.2",
                 message: "\(CharacterClasses.written(UInt32(byte))) is a control character, which a source file "
                    + "never holds. Remove it.")
        case 0x80...:
            refuseNonASCII()
        default:
            readPunctuator()
        }
    }

    /// Refuses a character or sequence that 4.12's table refuses, when one starts here.
    private mutating func refuseSequence() -> Bool {
        let next = offset + 1 < bytes.count ? bytes[offset + 1] : 0
        let afterNext = offset + 2 < bytes.count ? bytes[offset + 2] : 0
        let refused: (length: Int, code: DiagnosticCode, fix: String)? = switch (bytes[offset], next) {
        case (UInt8(ascii: ";"), _): (1, .unknownCharacter, "Remove it: a line end ends a statement.")
        case (UInt8(ascii: "'"), _): (1, .unknownCharacter, "Strings use double quotes.")
        case (UInt8(ascii: "&"), _) where next != UInt8(ascii: "&"): (1, .unknownCharacter, "Write `&&`.")
        case (UInt8(ascii: "|"), _) where next != UInt8(ascii: "|"): (1, .unknownCharacter, "Write `||`.")
        case (UInt8(ascii: "#"), _), (UInt8(ascii: "`"), _), (UInt8(ascii: "~"), _), (UInt8(ascii: "^"), _),
             (ASCII.backslash, _):
            (1, .unknownCharacter, "Remove it.")
        case (UInt8(ascii: "?"), ASCII.dot):
            (2, .unsupportedOperator, "There is no optional chaining. Check for `null` first, as in "
                + "`x != null ? x.y : fallback`. For a conditional, put a space after `?`.")
        case (UInt8(ascii: "+"), UInt8(ascii: "+")): (2, .unsupportedOperator, "Write `x = x + 1`.")
        case (UInt8(ascii: "-"), UInt8(ascii: "-")):
            (2, .unsupportedOperator, "Write `x = x - 1`. For two minus signs, write `a - -b`.")
        case (UInt8(ascii: "+"), UInt8(ascii: "=")), (UInt8(ascii: "-"), UInt8(ascii: "=")),
             (UInt8(ascii: "*"), UInt8(ascii: "=")), (UInt8(ascii: "/"), UInt8(ascii: "=")),
             (UInt8(ascii: "%"), UInt8(ascii: "=")):
            (2, .unsupportedOperator, "Write `x = x + y`.")
        case (UInt8(ascii: "="), UInt8(ascii: "=")) where afterNext == UInt8(ascii: "="):
            (3, .unsupportedOperator, "Write `==`.")
        case (UInt8(ascii: "!"), UInt8(ascii: "=")) where afterNext == UInt8(ascii: "="):
            (3, .unsupportedOperator, "Write `!=`.")
        case (ASCII.dot, ASCII.dot) where afterNext != ASCII.dot:
            (2, .unsupportedOperator, "A range is written `1...20`.")
        default: nil
        }
        guard let refused else { return false }
        let range = offset..<offset + refused.length
        let written = String(decoding: bytes[range], as: UTF8.self)
        let message = refused.code == .unknownCharacter
            ? "No token starts with `\(written)`. \(refused.fix)"
            : "The language has no `\(written)`. \(refused.fix)"
        halt(refused.code, range, rule: "4.12", found: written, message: message)
        return true
    }

    /// A character outside ASCII where only a string or a comment may hold one (4.9), unless 4.2 or 4.3 refuses it.
    private mutating func refuseNonASCII() {
        let step = UTF8Decoding.step(in: bytes, at: offset)
        let scalar = step.scalar ?? 0xFFFD
        let range = offset..<offset + step.length
        let written = CharacterClasses.written(scalar)
        if CharacterClasses.isForbidden(scalar) {
            halt(.forbiddenCharacter, range, rule: "4.2", message: "\(written) is a control, bidi or separator "
                + "character, which a source file never holds. Remove it.")
        } else if CharacterClasses.isDefaultIgnorable(scalar) {
            halt(.forbiddenCharacter, range, rule: "4.3", message: "\(written) is an invisible character. Remove it.")
        } else {
            let character = String(decoding: bytes[range], as: UTF8.self)
            halt(.nonASCII, range, rule: "4.9", found: character, message: "`\(character)` (\(written)) is not ASCII. "
                + "Names use the letters a to z and A to Z and the digits 0 to 9; text for people goes in a string.")
        }
    }

    /// A name, or the wildcard `_` (4.9).
    private mutating func readName() {
        let start = offset
        var end = start
        while end < bytes.count, ASCII.isWordByte(bytes[end]) { end += 1 }
        let written = String(decoding: bytes[start..<end], as: UTF8.self)
        if let underscore = bytes[start..<end].firstIndex(of: ASCII.underscore) {
            if end - start == 1 {
                emit(.punctuator(.underscore), start..<end)
            } else {
                halt(.underscoreInName, underscore..<underscore + 1, stopPoint: start, rule: "4.9", found: written,
                     message: "A name has no `_`. Write names in camel case, such as `unitPrice`.")
            }
            return
        }
        emit(.name, start..<end)
        if end - start > Lexer.maximumNameLength {
            check(.nameTooLong, start..<end, rule: "4.9", found: written, message: "The name has \(end - start) "
                + "characters; a name has at most \(Lexer.maximumNameLength). Shorten it.")
        }
    }

    private mutating func readNumberRun() {
        switch NumberRunReading.read(in: bytes, at: offset) {
        case .literal(let kind, let end, let ceiling):
            let range = offset..<end
            emit(kind, range)
            if let ceiling {
                check(.numberOutOfRange, range, rule: "4.13", found: String(decoding: bytes[range], as: UTF8.self),
                      message: ceiling)
            }
        case .problem(let code, let range, let message):
            halt(code, range, stopPoint: offset, rule: "4.11.10", found: String(decoding: bytes[range], as: UTF8.self),
                 message: message)
        }
    }

    private mutating func readStringLiteral() {
        let start = offset
        let isBlock = start + 2 < bytes.count && bytes[start + 1] == ASCII.quote && bytes[start + 2] == ASCII.quote
        let outcome = isBlock
            ? StringLiteralReading.readBlockString(in: bytes, at: start)
            : StringLiteralReading.readString(in: bytes, at: start)
        switch outcome {
        case .literal(let end, let value):
            emit(isBlock ? .blockStringLiteral : .stringLiteral, start..<end)
            let isNormalized = value.parts.allSatisfy { part in
                if case .text(let text) = part { Normalization.isNFC(text) } else { true }
            }
            if !isNormalized {
                let written = String(decoding: bytes[start..<end], as: UTF8.self)
                check(.notNormalized, start..<end, rule: "4.4", found: written,
                      message: "The string's text is not in Normalization Form C. Run `namus fmt`, which rewrites it "
                        + "in NFC.")
            }
        case .problem(let problem):
            halt(problem.code, problem.range, stopPoint: start, detectionPoint: problem.detectionPoint,
                 rule: problem.rule, message: problem.message)
        }
    }

    /// A generated-code hash: `@sha256:` and 64 lowercase hexadecimal digits (4.11.9).
    private mutating func readGeneratedCodeHash() {
        let start = offset
        let prefix = Array("@sha256:".utf8)
        let digitsStart = start + prefix.count
        if digitsStart <= bytes.count, Array(bytes[start..<digitsStart]) == prefix {
            var end = digitsStart
            while end < bytes.count, end - digitsStart < 64,
                  ASCII.isDigit(bytes[end]) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(bytes[end]) {
                end += 1
            }
            if end - digitsStart == 64, end == bytes.count || !ASCII.isWordByte(bytes[end]) {
                emit(.generatedCodeHash, start..<end)
                return
            }
        }
        var end = start + 1
        while end < bytes.count, ASCII.isWordByte(bytes[end]) || bytes[end] == ASCII.colon { end += 1 }
        let written = String(decoding: bytes[start..<end], as: UTF8.self)
        halt(.badHash, start..<end, rule: "4.11.9", found: written, message: "`\(written)` is not a generated-code "
            + "hash. Write `@sha256:` and 64 lowercase hexadecimal digits.")
    }

    /// The longest punctuator that starts here (4.12), keeping the bracket stack (4.7).
    private mutating func readPunctuator() {
        let start = offset
        let rest = bytes[start..<min(start + 3, bytes.count)]
        guard let punctuator = Punctuator.allCases
            .filter({ rest.starts(with: $0.rawValue.utf8) })
            .max(by: { $0.rawValue.utf8.count < $1.rawValue.utf8.count }) else {
            let written = String(decoding: bytes[start..<start + 1], as: UTF8.self)
            halt(.unknownCharacter, start..<start + 1, rule: "4.12", found: written,
                 message: "No token starts with `\(written)`. Remove it.")
            return
        }
        let range = start..<start + punctuator.rawValue.utf8.count
        switch punctuator {
        case .openParenthesis, .openBracket, .openBrace:
            guard brackets.count < Lexer.maximumOpenBrackets else {
                halt(.nestingTooDeep, range, rule: "4.7", message: "More than 64 brackets are open at once. Move "
                    + "part of the code into a component or a function of its own.")
                return
            }
            brackets.append((punctuator, start))
        case .closeParenthesis, .closeBracket, .closeBrace:
            let opening: Punctuator = switch punctuator {
            case .closeParenthesis: .openParenthesis
            case .closeBracket: .openBracket
            default: .openBrace
            }
            guard brackets.last?.punctuator == opening else {
                halt(.unmatchedBracket, range, rule: "4.7", found: punctuator.rawValue, message: "Nothing open "
                    + "matches this `\(punctuator.rawValue)`. Remove it, or open its block.")
                return
            }
            brackets.removeLast()
        default:
            break
        }
        emit(.punctuator(punctuator), range)
    }

    // MARK: - Results

    /// Adds a token, with the ignored text before it, and moves past it.
    private mutating func emit(_ kind: Token.Kind, _ range: Range<Int>) {
        let endsStatement: Bool = switch kind {
        case .name:
            !(Keyword(rawValue: String(decoding: bytes[range], as: UTF8.self))?.needsMore == true
                && tokens.last?.kind != .punctuator(.dot))
        case .integerLiteral, .decimalLiteral, .durationLiteral, .stringLiteral, .blockStringLiteral,
             .generatedCodeHash:
            true
        case .punctuator(let punctuator):
            [.closeParenthesis, .closeBracket, .closeBrace, .questionMark, .greaterThan, .underscore]
                .contains(punctuator)
        case .newline, .unread, .endOfFile:
            false
        }
        tokens.append(Token(kind: kind, range: range, leadingTrivia: trivia))
        trivia = []
        lastEndsStatement = endsStatement
        offset = range.upperBound
    }

    /// Records a value check of a token already read; reading goes on.
    private mutating func check(
        _ code: DiagnosticCode, _ range: Range<Int>, rule: String, found: String? = nil, message: String
    ) {
        valueChecks.append(Diagnostic(code, file: source.path, at: .span(source.span(range)), rule: rule,
                                      found: found, message: message))
    }

    /// Stops reading at the first lexical error: its span, and the stop point, which is the span's start unless the
    /// error is inside a longer token. The detection point is the span's start unless given.
    private mutating func halt(
        _ code: DiagnosticCode, _ range: Range<Int>, stopPoint: Int? = nil, detectionPoint: Int? = nil,
        rule: String, found: String? = nil, message: String
    ) {
        let error = Diagnostic(code, file: source.path, at: .span(source.span(range)), rule: rule, found: found,
                               message: message)
        stop = LexedFile.Stop(error: error, offset: stopPoint ?? range.lowerBound,
                              detectionPoint: detectionPoint ?? range.lowerBound)
    }
}
