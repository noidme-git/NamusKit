// MARK: Tokens

extension FormulaParser {
    /// One token of a formula's source.
    enum Token: Hashable {
        case integer(Int)
        case number(String)
        case string(String)
        case name(String)
        case symbol(String)
    }

    /// The symbols, longest first so `??` is read before `?`.
    private static let symbols = [
        "??", "||", "&&", "==", "!=", "<=", ">=", "?", ":", "<", ">", "+", "-", "*", "/", "%", "!", ".", "[", "]",
        "(", ")", ","
    ]

    /// The tokens of a formula's source: spaces between them dropped, each string, number, name and symbol read
    /// whole.
    static func tokenize(_ source: String) throws(FormulaSyntaxError) -> [Token] {
        try tokenizeWithStarts(source).tokens
    }

    /// The tokens of a formula's source, and where each starts, in Unicode scalars; an error names where the token
    /// it couldn't read starts.
    static func tokenizeWithStarts(_ source: String) throws(FormulaSyntaxError) -> (tokens: [Token], starts: [Int]) {
        let scalars = Array(source.unicodeScalars)
        var tokens: [Token] = []
        var starts: [Int] = []
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == " " {
                index += 1
                continue
            }
            let start = index
            do throws(FormulaSyntaxError) {
                if scalar == "'" || scalar == "\"" {
                    tokens.append(try readString(scalars, at: &index))
                } else if isDigit(scalar) {
                    tokens.append(try readNumber(scalars, at: &index))
                } else if scalar.isASCII, ASCII.isLetter(UInt8(scalar.value)) {
                    tokens.append(try readName(scalars, at: &index))
                } else {
                    tokens.append(try readSymbol(scalars, at: &index))
                }
            } catch {
                var located = error
                located.offset = start
                throw located
            }
            starts.append(start)
        }
        return (tokens, starts)
    }

    private static func syntaxError(_ message: String) -> FormulaSyntaxError {
        FormulaSyntaxError(kind: .syntax, message: message)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && ASCII.isDigit(UInt8(scalar.value))
    }

    /// The index after the run of digits starting at `index`.
    private static func endOfDigits(_ scalars: [Unicode.Scalar], from index: Int) -> Int {
        var end = index
        while end < scalars.count, isDigit(scalars[end]) { end += 1 }
        return end
    }

    /// A string, single- or double-quoted, closed with the quote it opened with; a backslash escapes only that quote
    /// or a backslash.
    private static func readString(
        _ scalars: [Unicode.Scalar],
        at index: inout Int
    ) throws(FormulaSyntaxError) -> Token {
        let quote = scalars[index]
        var text = ""
        index += 1
        while index < scalars.count {
            let next = scalars[index]
            if next == quote {
                index += 1
                return .string(text)
            }
            if next.value < 0x20 || next.value == 0x7F {
                throw syntaxError("A string literal can't hold a control character.")
            }
            if next == "\\" {
                guard index + 1 < scalars.count, [quote, "\\"].contains(scalars[index + 1]) else {
                    throw syntaxError("In a string literal, a backslash escapes only a quote or a backslash.")
                }
                text.unicodeScalars.append(scalars[index + 1])
                index += 2
            } else {
                text.unicodeScalars.append(next)
                index += 1
            }
        }
        throw syntaxError("A string literal isn't closed with \(Character(quote)).")
    }

    /// An integer, or a decimal number with digits on both sides of its point; at most 18 digits.
    private static func readNumber(
        _ scalars: [Unicode.Scalar],
        at index: inout Int
    ) throws(FormulaSyntaxError) -> Token {
        var end = endOfDigits(scalars, from: index)
        let isInteger = !(end + 1 < scalars.count && scalars[end] == "." && isDigit(scalars[end + 1]))
        if !isInteger { end = endOfDigits(scalars, from: end + 1) }
        let text = String(String.UnicodeScalarView(scalars[index..<end]))
        guard text.count <= 18 else { throw syntaxError("A number in a formula has at most 18 digits.") }
        index = end
        guard isInteger else { return .number(text) }
        guard let value = Int(text) else { throw syntaxError("The number \(text) is too large.") }
        return .integer(value)
    }

    /// A name: ASCII letters and digits, starting with a letter, at most an identifier's length.
    private static func readName(
        _ scalars: [Unicode.Scalar],
        at index: inout Int
    ) throws(FormulaSyntaxError) -> Token {
        var end = index
        while end < scalars.count, scalars[end].isASCII, ASCII.isLetterOrDigit(UInt8(scalars[end].value)) {
            end += 1
        }
        let name = String(String.UnicodeScalarView(scalars[index..<end]))
        guard name.utf8.count <= Identifier.maximumLength else {
            throw syntaxError("A name has at most 48 characters.")
        }
        index = end
        return .name(name)
    }

    /// One of the symbols, the longest that fits.
    private static func readSymbol(
        _ scalars: [Unicode.Scalar],
        at index: inout Int
    ) throws(FormulaSyntaxError) -> Token {
        let scalar = scalars[index]
        let rest = String(String.UnicodeScalarView(scalars[index..<min(index + 2, scalars.count)]))
        guard let symbol = symbols.first(where: { rest.hasPrefix($0) }) else {
            if !scalar.isASCII { throw syntaxError("Outside string literals, a formula is ASCII only.") }
            throw syntaxError(
                "A formula can't hold '\(scalar.value >= 0x20 ? String(scalar) : "?")'."
            )
        }
        index += symbol.unicodeScalars.count
        return .symbol(symbol)
    }
}
