import NamusSyntax

/// How the canonical format lays out each production of chapter 5 (spec 6.5 to 6.7): one rule per syntax kind, so a
/// change to the grammar touches one rule here.
enum ProductionRule: Equatable {
    /// The file: the header, the imports sorted (6.10), then the declarations, with the blank lines of 6.6.
    case file
    /// A list of lines between braces, its items in `order`. A member block keeps its groups apart with blank lines
    /// (`memberBlankLines`); any other list keeps a blank line only where the source had one (6.6).
    case lines(order: ItemOrder, memberBlankLines: Bool)
    /// A bracket list (6.5): its elements are its nodes, between its brackets.
    case bracketList
    /// A list of 3.3's CommaList that 6.5 never breaks: its tokens on one line, with no comma before its closing
    /// bracket (6.2).
    case oneLineList
    /// A clause list (6.5): its first token, then its elements, separated by commas.
    case clauseList
    /// A view call: its modifiers each on its own line, in the order a runtime applies them, and an empty argument
    /// list before its block left out (6.2, 6.6).
    case viewCall
    /// A match arm: its patterns are a clause list, and its statements stand on its line or on lines of their own
    /// (6.6).
    case matchArm
    /// An `on` handler or an alert button, whose block may be inline (6.6).
    case inlineBlock
    /// Any other production: its tokens on one line, spaced as 6.4 says.
    case tokens

    /// The rule for `kind`.
    init(_ kind: SyntaxKind) {
        switch kind {
        case .file: self = .file
        case .memberBlock: self = .lines(order: .members, memberBlankLines: true)
        case .functionBlock: self = .lines(order: .function, memberBlankLines: false)
        case .callBlock: self = .lines(order: .callBlock, memberBlankLines: false)
        case .alertBlock: self = .lines(order: .alert, memberBlankLines: false)
        case .exampleBlock: self = .lines(order: .example, memberBlankLines: false)
        case .block, .propertyBlock, .fieldBlock, .caseBlock, .armBlock:
            self = .lines(order: .source, memberBlankLines: false)
        case .parameters, .arguments, .payloadFields, .listLiteral, .mapLiteral: self = .bracketList
        case .typeParameters, .typeArguments, .functionType, .payloadNames, .patternNames: self = .oneLineList
        case .clause, .givenLine, .expectation: self = .clauseList
        case .viewCall: self = .viewCall
        case .matchArm: self = .matchArm
        case .onHandler, .alertButton: self = .inlineBlock
        default: self = .tokens
        }
    }

    /// Whether the production is a list of lines between braces: a block of some kind.
    var isBlock: Bool {
        if case .lines = self { true } else { false }
    }

    /// Whether the production is a CommaList of 3.3, between brackets, whose trailing comma is a second spelling: a
    /// list on one line has none (6.2), and a broken one has one after every element.
    var isCommaList: Bool {
        self == .bracketList || self == .oneLineList
    }
}
