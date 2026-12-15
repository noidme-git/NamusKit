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

    /// What is wrong with a refinement (8.5.3): its code, where, the step of 8.1 that finds it, and what to say.
    struct Problem: Error, Sendable {
        /// The code.
        let code: DiagnosticCode
        /// Where it is.
        let span: SourceSpan
        /// The step that finds it.
        let step: Step
        /// What is wrong.
        let message: String
    }

    /// The bounds the refinement `node` of `tree` gives a state of type `type` (8.5.3), or what is wrong with it; nil
    /// when the state has no type or the refinement can't be read. A refinement with a problem holds no value.
    static func reading(_ node: SyntaxNode, of type: StaticType?, in tree: SyntaxTree) -> Result<Bounds, Problem>? {
        guard let type = type?.unwrapped, let word = node.tokens.first else { return nil }
        let isRange = tree.text(word) == "in"
        guard isRange ? [.integer, .number, .decimal].contains(type) : type == .string || type == .id else {
            return .failure(Problem(code: .invalidFormat, span: node.span, step: .intermediateRepresentation,
                                    message: isRange ? "`in` bounds a state of type `integer`, `number` or `decimal`."
                                        : "`max` bounds a state of type `string` or `id`."))
        }
        guard isRange else { return maxLength(node, of: type, in: tree) }
        let numbers = node.nodes.filter { $0.kind == .signedNumber }
        guard numbers.count == 2 else { return nil }
        if type == .integer, let number = numbers.first(where: { $0.tokens.last?.kind == .decimalLiteral }) {
            return .failure(Problem(code: .typeMismatch, span: number.span, step: .source,
                                    message: "The bounds of an `integer` state are integers."))
        }
        guard let low = number(numbers[0], in: tree), let high = number(numbers[1], in: tree) else { return nil }
        guard low <= high else {
            return .failure(Problem(code: .outOfRange, span: node.span, step: .intermediateRepresentation,
                                    message: "The first bound is more than the second."))
        }
        return .success(Bounds(kind: .range(low, high)))
    }

    /// The bounds of `max n` on a state of type `type`.
    private static func maxLength(_ node: SyntaxNode, of type: StaticType, in tree: SyntaxTree)
        -> Result<Bounds, Problem>? {
        guard let count = node.tokens.last, let length = Int(tree.text(count)) else { return nil }
        guard length >= 1, length <= longestMax(for: type) else {
            return .failure(Problem(code: .outOfRange, span: tree.span(count), step: .intermediateRepresentation,
                                    message: "`max` is from 1 to \(longestMax(for: type)) on a state of this type."))
        }
        return .success(Bounds(kind: .maxLength(length)))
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
