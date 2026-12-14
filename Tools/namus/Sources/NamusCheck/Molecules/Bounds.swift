import Foundation
import NamusKitLanguage
import NamusSyntax

/// A state's refinement (spec 8.5.3), as the IR's `range` and `maxLength` hold it: the bounds a constant written to
/// the state must be inside, and what is wrong with the refinement itself. `null` is inside every bound.
struct Bounds: Sendable {
    /// What the refinement bounds.
    enum Kind: Sendable {
        /// `in a...b`: a number from `a` to `b`.
        case range(Decimal, Decimal)
        /// `max n`: a string or an id of at most `n` Unicode scalars.
        case maxLength(Int)
    }

    /// What it bounds.
    let kind: Kind

    /// The bounds, as a message writes them.
    var written: String {
        switch kind {
        case .range(let low, let high): "from \(low) to \(high)"
        case .maxLength(let length): "of at most \(length) characters"
        }
    }

    /// Whether the constant `node` of `tree` is inside the bounds. A constant whose value the check can't read,
    /// such as a case, is taken to be inside.
    func admits(_ node: SyntaxNode, in tree: SyntaxTree) -> Bool {
        switch kind {
        case .range(let low, let high):
            guard let value = Self.number(node, in: tree) else { return true }
            return value >= low && value <= high
        case .maxLength(let length):
            guard node.kind == .literalExpression, let token = node.tokens.first,
                  let text = tree.value(ofString: token)?.plainText else { return true }
            return text.unicodeScalars.count <= length
        }
    }

    /// The value of a number literal, with the `-` before it, or nil for any other node.
    static func number(_ node: SyntaxNode, in tree: SyntaxTree) -> Decimal? {
        let tokens = node.tokens
        guard node.kind == .literalExpression || node.kind == .prefixExpression || node.kind == .signedNumber,
              let last = tokens.last, last.kind == .integerLiteral || last.kind == .decimalLiteral,
              tokens.count == 1 || (tokens.count == 2 && tokens[0].kind == .punctuator(.minus)),
              let value = Decimal(string: tree.text(last), locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }
        return tokens.count == 2 ? -value : value
    }

    /// The most characters a `max` allows on a state of `type` (8.5.3): 65,536 on a `string`, 128 on an `id`.
    static func longestMax(for type: StaticType) -> Int {
        type == .id ? Limits.standard.contentIdentifierLength : Limits.standard.declaredStringLength
    }
}
