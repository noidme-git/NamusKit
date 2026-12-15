extension LexedFile {
    /// The tokens as the conformance corpus lists them (spec 12.1.1): one line per token, in order, NEWLINE
    /// tokens included. A line is the token's line and column joined by `:`, a space, its kind, a space, and its
    /// text as written in the source, as RFC 8785 writes a string. Ignored text has no line, and neither has the
    /// text after a stop point.
    ///
    /// ```swift
    /// Lexer.lex(SourceFile(path: "Total.nms", text: "let total = 90s\n")).tokenListing
    /// // 1:1 Name "let"
    /// // 1:5 Name "total"
    /// // 1:11 Punctuator "="
    /// // 1:13 DurationLiteral "90s"
    /// // 1:16 NEWLINE "\n"
    /// ```
    public var tokenListing: String {
        var listing = ""
        for token in tokens {
            guard let kind = Self.listedKind(of: token.kind) else { continue }
            let start = source.span(token.range)
            let text = String(decoding: source.bytes[token.range], as: UTF8.self)
            listing += "\(start.line):\(start.column) \(kind) \(JSONText.canonicalString(text))\n"
        }
        return listing
    }

    /// The kind's name in a listing, or nil for the tokens a listing leaves out.
    private static func listedKind(of kind: Token.Kind) -> String? {
        switch kind {
        case .name: "Name"
        case .integerLiteral: "IntegerLiteral"
        case .decimalLiteral: "DecimalLiteral"
        case .durationLiteral: "DurationLiteral"
        case .stringLiteral: "StringLiteral"
        case .blockStringLiteral: "BlockStringLiteral"
        case .generatedCodeHash: "GenHash"
        case .punctuator: "Punctuator"
        case .newline: "NEWLINE"
        case .unread, .endOfFile: nil
        }
    }
}
