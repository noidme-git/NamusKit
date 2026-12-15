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
