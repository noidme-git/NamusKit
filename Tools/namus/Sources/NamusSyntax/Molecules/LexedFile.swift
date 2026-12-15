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
