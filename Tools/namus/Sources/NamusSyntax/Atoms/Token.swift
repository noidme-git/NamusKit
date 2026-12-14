/// One token of a source file (spec 4.6): its kind, its bytes, and the ignored text just before it.
///
/// Tokens print the file back exactly: each token's ``leadingTrivia``, then its own bytes, in order, give every byte
/// of the file once. A file's tokens end with one ``Kind-swift.enum/endOfFile`` token, which holds no bytes of its
/// own and carries the ignored text at the end of the file.
public struct Token: Hashable, Sendable {
    /// What kind of token it is.
    public enum Kind: Hashable, Sendable {
        /// A name (4.9): a keyword, an identifier or a type name. The grammar tells them apart by spelling.
        case name
        /// A whole number, such as `42` (4.11.1).
        case integerLiteral
        /// A number with a decimal point, such as `499.00` (4.11.2).
        case decimalLiteral
        /// A length of time, such as `90s` (4.11.3).
        case durationLiteral
        /// A string on one line, in double quotes (4.11.4).
        case stringLiteral
        /// A string over several lines, in triple quotes (4.11.5).
        case blockStringLiteral
        /// The hash of a generated region, `@sha256:` and 64 hexadecimal digits (4.11.9).
        case generatedCodeHash
        /// A punctuator (4.12).
        case punctuator(Punctuator)
        /// A line end that ends a statement (4.7). Its bytes are the line terminator.
        case newline
        /// The text from the lexer's stop point to the end of the file, which it doesn't read (4.6).
        case unread
        /// The end of the file. It holds no bytes.
        case endOfFile
    }

    /// What kind of token it is.
    public let kind: Kind
    /// The token's bytes in the file, without the ignored text before it.
    public let range: Range<Int>
    /// The ignored text between the previous token and this one: white space, line ends and comments.
    public let leadingTrivia: [Trivia]
}

/// A run of ignored text (spec 4.6), which separates tokens and means nothing to the grammar.
public struct Trivia: Hashable, Sendable {
    /// What kind of ignored text it is.
    public enum Kind: Hashable, Sendable {
        /// Spaces and tabs.
        case whitespace
        /// A line feed, or a carriage return and a line feed, that is not a ``Token/Kind-swift.enum/newline`` token.
        case lineTerminator
        /// A comment from `//` to the end of its line, without the line terminator.
        case lineComment
        /// A comment from `///` to the end of its line, which documents what follows it (4.8).
        case docComment
    }

    /// What kind of ignored text it is.
    public let kind: Kind
    /// Its bytes in the file.
    public let range: Range<Int>
}

/// A punctuator (spec 4.12), named for how it's written; the grammar gives it its meaning.
public enum Punctuator: String, CaseIterable, Hashable, Sendable {
    /// `(`
    case openParenthesis = "("
    /// `)`
    case closeParenthesis = ")"
    /// `{`
    case openBrace = "{"
    /// `}`
    case closeBrace = "}"
    /// `[`
    case openBracket = "["
    /// `]`
    case closeBracket = "]"
    /// `,`
    case comma = ","
    /// `:`
    case colon = ":"
    /// `.`
    case dot = "."
    /// `...`
    case ellipsis = "..."
    /// `=`
    case equals = "="
    /// `=>`
    case fatArrow = "=>"
    /// `->`
    case arrow = "->"
    /// `$`
    case dollar = "$"
    /// `?`
    case questionMark = "?"
    /// `??`
    case doubleQuestionMark = "??"
    /// `_`, the wildcard, written where it touches no letter, digit or other `_`.
    case underscore = "_"
    /// `==`
    case doubleEquals = "=="
    /// `!=`
    case notEquals = "!="
    /// `<`
    case lessThan = "<"
    /// `<=`
    case lessThanOrEquals = "<="
    /// `>`
    case greaterThan = ">"
    /// `>=`
    case greaterThanOrEquals = ">="
    /// `+`
    case plus = "+"
    /// `-`
    case minus = "-"
    /// `*`
    case asterisk = "*"
    /// `/`
    case slash = "/"
    /// `%`
    case percent = "%"
    /// `!`
    case exclamationMark = "!"
    /// `&&`
    case doubleAmpersand = "&&"
    /// `||`
    case doubleBar = "||"
}
