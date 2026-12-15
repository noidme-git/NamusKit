/// The value of a string literal or a block string literal (spec 4.11.4, 4.11.5): its text, with each escape
/// replaced, and its interpolations, in order.
package struct StringLiteralValue: Hashable, Sendable {
    /// One part of a value.
    package enum Part: Hashable, Sendable {
        /// Text between interpolations.
        case text(String)
        /// An interpolation: its path as written, such as `lines[0].title`, and the bytes of the file the path is
        /// written in, without the braces.
        case interpolation(path: String, range: Range<Int>)
    }

    /// The parts, in order. Two text parts never stand side by side.
    package let parts: [Part]

    /// The value's text, when it has no interpolation.
    package var plainText: String? {
        var text = ""
        for part in parts {
            guard case .text(let segment) = part else { return nil }
            text += segment
        }
        return text
    }
}

extension SyntaxTree {
    /// The value of `token`, a string literal or a block string literal of this tree; nil for any other token, or
    /// for a literal the lexer stopped at.
    package func value(ofString token: Token) -> StringLiteralValue? {
        let start = token.range.lowerBound
        let outcome: StringLiteralReading.Outcome
        switch token.kind {
        case .stringLiteral: outcome = StringLiteralReading.readString(in: source.bytes, at: start)
        case .blockStringLiteral: outcome = StringLiteralReading.readBlockString(in: source.bytes, at: start)
        default: return nil
        }
        guard case .literal(_, let value) = outcome else { return nil }
        return value
    }
}
