/// Reads a source file into tokens, as chapter 4 of the language says.
///
/// Reading is total: any bytes give a result, and the result's tokens print the file back exactly (each token's
/// leading trivia, then its bytes, in order). The lexer checks the file's size, then its encoding, then reads tokens
/// from the first byte. It stops at its first lexical error and reads no token from the text that holds it (4.6):
/// the text from that stop point to the end of the file is one ``Token/Kind-swift.enum/unread`` token. Value checks
/// (N1004, N1008, N1021) don't stop it: it reports them and goes on.
///
/// ```swift
/// let lexed = Lexer.lex(SourceFile(path: "Shop.nms", text: "screen Shop() {\n  state unit_price: integer\n}\n"))
/// lexed.stop?.error.code     // N1019, underscoreInName
/// lexed.stop?.offset         // 24: a parser reads only the tokens before `unit_price`
/// ```
public enum Lexer {
    /// The most bytes a source file holds (4.13). A tool that reads files needs only this many and one more: the lexer
    /// reports a larger file from its first byte past the limit (N1002).
    public static let maximumFileBytes = 65_536
    /// The most brackets open at once (4.13).
    static let maximumOpenBrackets = 64
    /// The most characters in a name (4.13).
    static let maximumNameLength = 48

    /// Reads `source` into tokens.
    public static func lex(_ source: SourceFile) -> LexedFile {
        var reader = TokenReader(source: source)
        reader.read()
        return reader.result()
    }
}

/// A source file read into tokens: what ``Lexer/lex(_:)`` gives.
public struct LexedFile: Sendable {
    /// Where the lexer stopped: its first lexical error (4.6).
    public struct Stop: Hashable, Sendable {
        /// The file's first lexical error.
        public let error: Diagnostic
        /// The stop point: where the token that holds the error starts, or the end of the file for an unclosed
        /// bracket, or 0 when the file's size or encoding is refused. A parser reads only the tokens before it, and
        /// reaching their end is no syntax error.
        public let offset: Int
        /// Where reading found the error. A syntax error comes first only when its detection point is earlier.
        public let detectionPoint: Int
    }

    /// The file read.
    public let source: SourceFile
    /// The tokens, ending with one ``Token/Kind-swift.enum/endOfFile`` token. After a stop, the text from the stop
    /// point on is one ``Token/Kind-swift.enum/unread`` token before it.
    public let tokens: [Token]
    /// Where the lexer stopped, or nil when the file has no lexical error.
    public let stop: Stop?
    /// The value checks of the tokens before the stop point, in the order they were read. They're static errors: a
    /// compiler reports them, a formatter doesn't (4.1).
    public let valueChecks: [Diagnostic]

    /// What a compiler reports for the file: its first lexical error when it has one, and otherwise its value checks.
    public var diagnostics: [Diagnostic] { stop.map { [$0.error] } ?? valueChecks }
}
