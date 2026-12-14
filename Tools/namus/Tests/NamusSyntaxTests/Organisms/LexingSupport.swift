@testable import NamusSyntax

/// Reads `text` as the file `Test.nms`.
func lexed(_ text: String) -> LexedFile {
    Lexer.lex(SourceFile(path: "Test.nms", text: text))
}

/// The first lexical error of `text`, written `N1003@1..<2` from its code and span, or nil when there is none.
func firstError(_ text: String) -> String? {
    lexed(text).stop.map(written)
}

/// A stop's error, written `N1003@1..<2`.
func written(_ stop: LexedFile.Stop) -> String {
    written(stop.error)
}

/// A diagnostic, written `N1003@1..<2` from its code and span.
func written(_ diagnostic: Diagnostic) -> String {
    guard case .span(let span) = diagnostic.location else { return "\(diagnostic.code)@nowhere" }
    return "\(diagnostic.code)@\(span.start)..<\(span.end)"
}

/// The tokens of `text`, each written as its kind and its text: `name x`, `+`, `NEWLINE`, `EOF`.
func tokens(_ text: String) -> [String] {
    let lexed = lexed(text)
    return lexed.tokens.map { token in
        let text = String(decoding: lexed.source.bytes[token.range], as: UTF8.self)
        return switch token.kind {
        case .name: "name \(text)"
        case .integerLiteral: "integer \(text)"
        case .decimalLiteral: "decimal \(text)"
        case .durationLiteral: "duration \(text)"
        case .stringLiteral: "string \(text)"
        case .blockStringLiteral: "block \(text)"
        case .generatedCodeHash: "hash \(text)"
        case .punctuator: text
        case .newline: "NEWLINE"
        case .unread: "unread \(text)"
        case .endOfFile: "EOF"
        }
    }
}

/// The file's bytes as its tokens print them: each token's leading trivia, then the token, in order.
func printed(_ lexed: LexedFile) -> [UInt8] {
    lexed.tokens.flatMap { token in
        token.leadingTrivia.flatMap { lexed.source.bytes[$0.range] } + lexed.source.bytes[token.range]
    }
}
