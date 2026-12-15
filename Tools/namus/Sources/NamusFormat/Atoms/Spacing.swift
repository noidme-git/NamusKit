import NamusSyntax

/// The spaces within a line (spec 6.4): tokens on one line have one space between them, except where the table of
/// 6.4 says none. Each row of that table is one case here, keyed by the token and the production that holds it.
enum Spacing {
    /// A token as 6.4 looks at it: its punctuator or word, and the production that holds it.
    struct Side: Equatable {
        /// The token's punctuator, if it is one.
        let punctuator: Punctuator?
        /// The token's text, if it is a name: `try` matters.
        let word: String?
        /// The node the token stands in directly.
        let production: SyntaxKind
    }

    /// Whether one space stands between `left` and `right` on a line.
    static func hasSpace(between left: Side, and right: Side) -> Bool {
        if let punctuator = left.punctuator, !hasSpace(after: punctuator, in: left.production, before: right) {
            return false
        }
        if let punctuator = right.punctuator, !hasSpace(before: punctuator, in: right.production, after: left) {
            return false
        }
        return true
    }

    /// The `.` of a member access, a qualified name or a modifier: no space on either side (`p.title`, `shop.Product`,
    /// `.lineLimit(2)`).
    private static let memberDots: Set<SyntaxKind> = [
        .memberExpression, .recordUpdateExpression, .qualifiedName, .useName, .callee, .type, .bindingReference,
        .modifier
    ]

    /// The `.` that starts an implicit member, a pattern or a button's role: a space before it and none after
    /// (`role: .title`, `case .a, .b`, `button "Cancel" role .cancel`).
    private static let leadingDots: Set<SyntaxKind> = [.implicitMemberExpression, .pattern, .alertButton]

    /// The `(` with no space before it: of Arguments, Parameters, PayloadNames, PatternNames and a case's fields.
    private static let attachedParentheses: Set<SyntaxKind> = [
        .arguments, .parameters, .payloadNames, .patternNames, .payloadFields
    ]

    /// The `<` and `>` of type parameters and type arguments: no space inside them, nor before `<`.
    private static let typeBrackets: Set<SyntaxKind> = [.typeArguments, .typeParameters]

    /// Whether a space may follow `punctuator`, which stands in `production`.
    private static func hasSpace(after punctuator: Punctuator, in production: SyntaxKind, before right: Side) -> Bool {
        switch punctuator {
        case .openParenthesis, .openBracket, .ellipsis, .dollar: false
        case .exclamationMark: production != .prefixExpression
        case .minus: production != .prefixExpression && production != .signedNumber
        case .dot: !memberDots.contains(production) && !leadingDots.contains(production)
        case .lessThan: !typeBrackets.contains(production)
        case .openBrace: right.punctuator != .closeBrace
        default: true
        }
    }

    /// Whether a space may come before `punctuator`, which stands in `production`.
    private static func hasSpace(before punctuator: Punctuator, in production: SyntaxKind, after left: Side) -> Bool {
        switch punctuator {
        case .closeParenthesis, .closeBracket, .comma, .ellipsis: false
        case .openParenthesis: !attachedParentheses.contains(production)
        case .openBracket: production != .indexExpression
        case .dot: !memberDots.contains(production)
        case .colon: production == .conditionalExpression
        case .lessThan, .greaterThan: !typeBrackets.contains(production)
        case .questionMark: production != .type && left.word != Keyword.try.rawValue
        default: true
        }
    }
}
