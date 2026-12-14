/// Reads string literals and block string literals (spec 4.11.4 and 4.11.5): where one ends and its value, or the
/// first error it holds, by detection point (4.6).
enum StringLiteralReading {
    /// A literal's value: its text segments, with each escape replaced, and its interpolations, in order.
    struct Value: Equatable {
        /// One part of a value.
        enum Part: Equatable {
            /// Text between interpolations.
            case text(String)
            /// An interpolation's path as written, such as `lines[0].title`.
            case interpolation(String)
        }

        /// The parts, in order. Two text parts never stand side by side.
        var parts: [Part]
    }

    /// An error a literal holds.
    struct Problem: Equatable {
        /// The error's code.
        let code: DiagnosticCode
        /// The error's span.
        let range: Range<Int>
        /// Where reading finds the error (4.6).
        let detectionPoint: Int
        /// The section that defines the rule.
        let rule: String
        /// What is wrong, and the fix.
        let message: String

        /// Whether this error comes before `other`: by detection point, then by the lower code (4.6).
        func precedes(_ other: Problem) -> Bool {
            (detectionPoint, code.number) < (other.detectionPoint, other.code.number)
        }
    }

    /// What reading a literal gives.
    enum Outcome: Equatable {
        /// The literal ends just before `end`, and holds `value`.
        case literal(end: Int, value: Value)
        /// The literal holds an error; this is its first.
        case problem(Problem)
    }

    /// Reads the string literal whose opening `"` is at `start`.
    static func readString(in bytes: [UInt8], at start: Int) -> Outcome {
        let lineEnd = endOfLine(in: bytes, from: start + 1)
        var value = ValueBuilder()
        let scan = scanText(bytes, from: start + 1, to: lineEnd, closesAtQuote: true, rule: "4.11.4", into: &value)
        if let problem = scan.problem { return .problem(problem) }
        if let end = scan.closedAt { return .literal(end: end, value: value.finish()) }
        let message = lineEnd == bytes.count
            ? "The string does not close before the end of the file. Close it with `\"`."
            : "The string does not close before the end of its line. Close it with `\"`; text over several lines "
                + "goes in a block string, between `\"\"\"` lines."
        return .problem(Problem(
            code: .unterminatedString, range: start..<start + 1, detectionPoint: lineEnd, rule: "4.11.4",
            message: message
        ))
    }

    /// Reads the block string literal whose opening `"""` is at `start` (BlockStringRead and BlockStringValue).
    static func readBlockString(in bytes: [UInt8], at start: Int) -> Outcome {
        let opening = start..<start + 3
        var offset = opening.upperBound
        while offset < bytes.count, bytes[offset] == ASCII.space || bytes[offset] == ASCII.tab { offset += 1 }
        guard let firstLine = endOfLineTerminator(in: bytes, at: offset) else {
            return .problem(Problem(
                code: .badBlockString, range: opening, detectionPoint: start, rule: "4.11.5",
                message: "An opening `\"\"\"` ends its line. Start the text on the next line."
            ))
        }
        offset = firstLine
        var lines: [Range<Int>] = []
        var problems: [Problem] = []
        var closing: (indent: Int, end: Int)?
        while closing == nil {
            guard offset < bytes.count else {
                problems.append(Problem(
                    code: .unterminatedString, range: opening, detectionPoint: bytes.count, rule: "4.11.5",
                    message: "The block string does not close before the end of the file. End it with `\"\"\"` on "
                        + "a line of its own."
                ))
                break
            }
            let line = offset..<endOfLine(in: bytes, from: offset)
            let indent = leadingSpaces(in: bytes, line)
            if isTripleQuote(in: bytes, at: line.lowerBound + indent, before: line.upperBound) {
                closing = (indent, line.lowerBound + indent + 3)
            } else {
                problems += layoutProblems(in: bytes, line)
                lines.append(line)
                offset = endOfLineTerminator(in: bytes, at: line.upperBound) ?? line.upperBound
            }
        }
        var value = ValueBuilder()
        let indent = closing?.indent ?? 0
        for (index, line) in lines.enumerated() {
            if index > 0 { value.append("\n") }
            guard !line.isEmpty else { continue }
            var textStart = line.lowerBound + indent
            if leadingSpaces(in: bytes, line) < indent {
                problems.append(Problem(
                    code: .badBlockString, range: line, detectionPoint: line.lowerBound, rule: "4.11.5",
                    message: "Every line of a block string is indented at least as far as its closing `\"\"\"`."
                ))
                textStart = line.lowerBound
            }
            let scan = scanText(bytes, from: textStart, to: line.upperBound, closesAtQuote: false, rule: "4.11.5",
                                into: &value)
            if let problem = scan.problem { problems.append(problem) }
        }
        if let first = problems.min(by: { $0.precedes($1) }) { return .problem(first) }
        return .literal(end: closing?.end ?? bytes.count, value: value.finish())
    }

    // MARK: - Lines

    /// The offset of the line terminator after `start`, or the end of the file: a line feed, or a carriage return
    /// that a line feed follows. A carriage return alone ends no line.
    static func endOfLine(in bytes: [UInt8], from start: Int) -> Int {
        var offset = start
        while offset < bytes.count {
            if bytes[offset] == ASCII.lineFeed { return offset }
            if bytes[offset] == ASCII.carriageReturn, offset + 1 < bytes.count, bytes[offset + 1] == ASCII.lineFeed {
                return offset
            }
            offset += 1
        }
        return bytes.count
    }

    /// The offset after the line terminator at `offset`, or nil when none is there.
    static func endOfLineTerminator(in bytes: [UInt8], at offset: Int) -> Int? {
        guard offset < bytes.count else { return nil }
        if bytes[offset] == ASCII.lineFeed { return offset + 1 }
        if bytes[offset] == ASCII.carriageReturn, offset + 1 < bytes.count, bytes[offset + 1] == ASCII.lineFeed {
            return offset + 2
        }
        return nil
    }

    /// How many U+0020 characters start `line`.
    private static func leadingSpaces(in bytes: [UInt8], _ line: Range<Int>) -> Int {
        bytes[line].prefix { $0 == ASCII.space }.count
    }

    /// Whether `"""` starts at `offset` and ends by `limit`.
    private static func isTripleQuote(in bytes: [UInt8], at offset: Int, before limit: Int) -> Bool {
        offset + 3 <= limit && bytes[offset..<offset + 3].allSatisfy { $0 == ASCII.quote }
    }

    /// The errors of a block string's line that its layout alone shows: a `"""` inside it, and spaces at its end.
    private static func layoutProblems(in bytes: [UInt8], _ line: Range<Int>) -> [Problem] {
        var problems: [Problem] = []
        if let quotes = line.first(where: { isTripleQuote(in: bytes, at: $0, before: line.upperBound) }) {
            problems.append(Problem(
                code: .badBlockString, range: quotes..<quotes + 3, detectionPoint: quotes, rule: "4.11.5",
                message: "A line of a block string holds `\"\"\"`, which would end it. Write one of the three quotes "
                    + "as `\\\"`."
            ))
        }
        if line.last.map({ bytes[$0] == ASCII.space }) == true {
            let spaces = (line.lowerBound...line.upperBound - 1).reversed().prefix { bytes[$0] == ASCII.space }
            let range = (spaces.last ?? line.lowerBound)..<line.upperBound
            problems.append(Problem(
                code: .badBlockString, range: range, detectionPoint: range.lowerBound, rule: "4.11.5",
                message: "A line of a block string does not end with a space. Remove the spaces at its end."
            ))
        }
        return problems
    }

    // MARK: - Text

    /// Builds a value from its scalars and interpolations.
    private struct ValueBuilder {
        private var parts: [Value.Part] = []
        private var text = String.UnicodeScalarView()

        mutating func append(_ scalar: Unicode.Scalar) { text.append(scalar) }

        mutating func interpolate(_ path: String) {
            flush()
            parts.append(.interpolation(path))
        }

        mutating func finish() -> Value {
            flush()
            return Value(parts: parts)
        }

        private mutating func flush() {
            guard !text.isEmpty else { return }
            parts.append(.text(String(text)))
            text = String.UnicodeScalarView()
        }
    }

    /// What scanning text gives: where a closing quote ended it, or its first error.
    private struct Scan {
        var closedAt: Int?
        var problem: Problem?
    }

    /// Reads string text from `start` up to `limit`, which no line terminator crosses, into `value`. With
    /// `closesAtQuote`, a `"` ends it, and `closedAt` is the offset after that quote. Stops at the first error.
    private static func scanText(
        _ bytes: [UInt8], from start: Int, to limit: Int, closesAtQuote: Bool, rule: String,
        into value: inout ValueBuilder
    ) -> Scan {
        var offset = start
        while offset < limit {
            switch bytes[offset] {
            case ASCII.quote where closesAtQuote:
                return Scan(closedAt: offset + 1)
            case ASCII.tab:
                return Scan(problem: Problem(
                    code: .badEscape, range: offset..<offset + 1, detectionPoint: offset, rule: rule,
                    message: "A raw tab in a string. Write `\\t`."
                ))
            case ASCII.carriageReturn:
                return Scan(problem: Problem(
                    code: .forbiddenCharacter, range: offset..<offset + 1, detectionPoint: offset, rule: "4.1",
                    message: "A carriage return without a line feed after it. End a line with LF, or CR LF."
                ))
            case ASCII.backslash:
                switch readEscape(in: bytes, at: offset, before: limit, rule: rule) {
                case .scalar(let scalar, let end):
                    value.append(scalar)
                    offset = end
                case .problem(let problem):
                    return Scan(problem: problem)
                }
            case ASCII.openBrace:
                guard let (path, end) = readPath(in: bytes, at: offset, before: limit) else {
                    return Scan(problem: Problem(
                        code: .badInterpolation, range: offset..<offset + 1, detectionPoint: offset, rule: "4.11.4",
                        message: "`{` starts no path. An interpolation is a name and its fields, such as "
                            + "`{product.title}`; write `\\{` for a brace."
                    ))
                }
                value.interpolate(path)
                offset = end
            default:
                let step = UTF8Decoding.step(in: bytes, at: offset)
                let scalar = step.scalar ?? 0xFFFD
                if CharacterClasses.isForbidden(scalar) {
                    return Scan(problem: Problem(
                        code: .forbiddenCharacter, range: offset..<offset + step.length, detectionPoint: offset,
                        rule: "4.2",
                        message: "\(CharacterClasses.written(scalar)) is a control, bidi or separator character, "
                            + "which a source file never holds. Remove it, or write it as an escape."
                    ))
                }
                if CharacterClasses.isDefaultIgnorable(scalar), !CharacterClasses.isAllowedRawInString(scalar) {
                    return Scan(problem: Problem(
                        code: .forbiddenCharacter, range: offset..<offset + step.length, detectionPoint: offset,
                        rule: "4.3",
                        message: "\(CharacterClasses.written(scalar)) is an invisible character. Write it as an "
                            + "escape, `\\u{\(String(scalar, radix: 16))}`, so it can be seen."
                    ))
                }
                value.append(Unicode.Scalar(scalar) ?? "\u{FFFD}")
                offset += step.length
            }
        }
        return Scan()
    }

    /// What reading an escape gives.
    private enum Escape {
        case scalar(Unicode.Scalar, end: Int)
        case problem(Problem)
    }

    /// Reads the escape whose `\` is at `offset`, in text that ends at `limit`.
    private static func readEscape(in bytes: [UInt8], at offset: Int, before limit: Int, rule: String) -> Escape {
        let next = offset + 1
        guard next < limit else {
            return .problem(Problem(
                code: .badEscape, range: offset..<offset + 1, detectionPoint: offset, rule: rule,
                message: "A `\\` at the end of a line escapes nothing. Write `\\\\` for a backslash."
            ))
        }
        switch bytes[next] {
        case ASCII.quote: return .scalar("\"", end: next + 1)
        case ASCII.backslash: return .scalar("\\", end: next + 1)
        case ASCII.openBrace: return .scalar("{", end: next + 1)
        case UInt8(ascii: "n"): return .scalar("\n", end: next + 1)
        case UInt8(ascii: "t"): return .scalar("\t", end: next + 1)
        case UInt8(ascii: "u"):
            if let (scalar, end) = readUnicodeEscape(in: bytes, at: next + 1, before: limit) {
                return .scalar(scalar, end: end)
            }
            return .problem(Problem(
                code: .badEscape, range: offset..<next + 1, detectionPoint: offset, rule: rule,
                message: "`\\u` takes one to six hexadecimal digits in braces, of a Unicode scalar value, such as "
                    + "`\\u{1F600}`."
            ))
        default:
            let step = UTF8Decoding.step(in: bytes, at: next)
            // Printable ASCII is quoted; any other character is named by its code point, since quoted it could
            // draw nothing, draw on the backslash, or act on the terminal that shows the message.
            let escape = (0x20...0x7E).contains(bytes[next])
                ? "`\\\(Character(Unicode.Scalar(bytes[next])))` is"
                : "A `\\` followed by \(CharacterClasses.written(step.scalar ?? 0xFFFD)) is"
            return .problem(Problem(
                code: .badEscape, range: offset..<next + step.length, detectionPoint: offset, rule: rule,
                message: "\(escape) not an escape. Write `\\\"`, `\\\\`, `\\{`, `\\n`, `\\t` or `\\u{…}`."
            ))
        }
    }

    /// Reads `{`, one to six hexadecimal digits and `}` from `offset`: the scalar they name and the offset after.
    private static func readUnicodeEscape(
        in bytes: [UInt8], at offset: Int, before limit: Int
    ) -> (Unicode.Scalar, Int)? {
        guard offset < limit, bytes[offset] == ASCII.openBrace else { return nil }
        var end = offset + 1
        var value: UInt32 = 0
        while end < limit, end - offset <= 6, let digit = ASCII.hexValue(bytes[end]) {
            value = value * 16 + digit
            end += 1
        }
        let digits = end - offset - 1
        guard (1...6).contains(digits), end < limit, bytes[end] == ASCII.closeBrace,
              let scalar = Unicode.Scalar(value) else { return nil }
        return (scalar, end + 1)
    }

    /// Reads an interpolation's path from the `{` at `offset`: the path as written and the offset after its `}`, or
    /// nil when `{` starts no path (4.11.4).
    private static func readPath(in bytes: [UInt8], at offset: Int, before limit: Int) -> (String, Int)? {
        var end = offset + 1
        func lowerName() -> Bool {
            let start = end
            guard end < limit, ASCII.isLowercaseLetter(bytes[end]) else { return false }
            while end < limit, ASCII.isLetter(bytes[end]) || ASCII.isDigit(bytes[end]) { end += 1 }
            if end < limit, bytes[end] == ASCII.underscore { return false }
            let word = String(decoding: bytes[start..<end], as: UTF8.self)
            return Keyword(rawValue: word)?.isHard != true && !Keyword.reservedWords.contains(word)
        }
        guard lowerName() else { return nil }
        while end < limit {
            switch bytes[end] {
            case ASCII.dot:
                end += 1
                guard lowerName() else { return nil }
            case ASCII.openBracket:
                end += 1
                guard end < limit, ASCII.isDigit(bytes[end]) else { return nil }
                if bytes[end] == ASCII.zero {
                    end += 1
                } else {
                    while end < limit, ASCII.isDigit(bytes[end]) { end += 1 }
                }
                guard end < limit, bytes[end] == ASCII.closeBracket else { return nil }
                end += 1
            case ASCII.closeBrace:
                return (String(decoding: bytes[offset + 1..<end], as: UTF8.self), end + 1)
            default:
                return nil
            }
        }
        return nil
    }
}
