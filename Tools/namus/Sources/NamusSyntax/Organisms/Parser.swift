/// Reads a source file into a syntax tree, as chapter 5 of the language says.
///
/// Reading is total: any bytes give a whole tree, which prints the file back exactly. The parser reads the tokens
/// before the lexer's stop point (4.6). When it can't accept a token it reports the code 5.12 gives and reads on,
/// so a file with errors still gives a tree; ``SyntaxTree/firstError`` is the error a compiler and a formatter
/// report first. A file with no other lexical or syntax error is then checked for comments the formatter can't
/// place (6.8, N1035).
///
/// ```swift
/// let tree = Parser.parse(SourceFile(path: "Colon.nms", text: "screen Colon() {\n  state count integer\n}\n"))
/// tree.firstError?.code   // N1030, unexpectedToken: `:` was expected before `integer`
/// ```
public enum Parser {
    /// The most brackets open at once that a file may have for the parser to read it on the calling thread. A file
    /// that nests deeper is read on a thread with a large stack (``LargeStack``), since the parser's depth grows
    /// with the nesting.
    static let nestingReadInPlace = 16

    /// Reads `source` into a tree.
    public static func parse(_ source: SourceFile) -> SyntaxTree {
        let reader = SyntaxReader(Lexer.lex(source))
        let tree = reader.deepestNesting <= nestingReadInPlace
            ? reader.reading()
            : LargeStack.run { reader.reading() }
        guard tree.lexed.stop == nil, tree.syntaxErrors.isEmpty else { return tree }
        return tree.adding(CommentPlacement.misplacedComments(in: tree))
    }
}
