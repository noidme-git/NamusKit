import NamusSyntax

/// The order the canonical format prints a list's items in (spec 6.6, 6.7). Each item has a rank, and items of the
/// same rank keep their order: the order of statements is behaviour, so it never changes.
enum ItemOrder: Hashable {
    /// As written: statements, fields, cases, arms, the properties of an entry or an endpoint.
    case source
    /// A member block, by the groups of 6.7.
    case members
    /// A function's block: its statements are one group between group 3 and group 11 (6.7).
    case function
    /// A call's block: views, then slot fills, then `on` handlers (6.6).
    case callBlock
    /// An alert: properties, then buttons (6.6).
    case alert
    /// An example: `given` lines, then `expect` lines (6.6).
    case example

    /// The rank of an item of `kind` whose first word is `keyword`. In a member block and a function's block the
    /// rank is the group of 6.7 times ten, plus the kind's place in its group.
    func rank(of kind: SyntaxKind, keyword: String?) -> Int {
        switch self {
        case .source: 0
        case .members: Self.memberRank(of: kind, keyword: keyword) ?? 80
        case .function: Self.memberRank(of: kind, keyword: keyword) ?? 35
        case .callBlock: kind == .slotFill ? 1 : kind == .onHandler ? 2 : 0
        case .alert: kind == .alertButton ? 1 : 0
        case .example: kind == .expectation ? 1 : 0
        }
    }

    /// Whether two items are in different groups of 6.7, which a member block keeps apart with a blank line.
    static func isNewGroup(_ rank: Int, after previous: Int) -> Bool {
        rank / 10 != previous / 10
    }

    /// The ranks of a view call's modifiers, named `names` in source order (6.6): the modifiers a runtime applies,
    /// in the order it applies them (11.6 rule 7), then `fallback` and `id`, then any other name in code point
    /// order. Modifiers with one name have one rank, so they keep their order.
    static func modifierRanks(_ names: [String]) -> [Int] {
        let others = Set(names).subtracting(appliedModifiers).sorted {
            $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars)
        }
        let rank = Dictionary(uniqueKeysWithValues: (appliedModifiers + others).enumerated().map { ($1, $0) })
        return names.map { rank[$0] ?? 0 }
    }

    /// The rank of a member by the table of 6.7, or nil for a statement: in a member block, the root view of a
    /// screen or a component, first in group 8; in a function's block, its statements.
    private static func memberRank(of kind: SyntaxKind, keyword: String?) -> Int? {
        switch kind {
        case .property: 10
        case .clause: clauseRanks[keyword ?? ""] ?? 20
        case .example: 30
        case .eventMember: 40
        case .sourceMember: 50
        case .stateMember: 51
        case .derivedMember: 52
        case .onHandler: 60
        case .actionMember: 61
        case .alertMember: 62
        case .entry: 70
        case .regionMember: keyword == Keyword.bottom.rawValue ? 82 : 81
        case .previewMember: 90
        case .promptText: keyword == Keyword.asks.rawValue ? 101 : 100
        case .says: 110
        case .genRegion: 111
        default: nil
        }
    }

    /// The clauses' ranks: `uses`, `may`, `must`, `never` and `needs` in group 2, `limits` in group 10.
    private static let clauseRanks: [String: Int] = [
        Keyword.uses.rawValue: 20, Keyword.may.rawValue: 21, Keyword.must.rawValue: 22, Keyword.never.rawValue: 23,
        Keyword.needs.rawValue: 24, Keyword.limits.rawValue: 102
    ]

    /// The modifiers a runtime applies around a view, the first applied first (11.6 rule 7), then `fallback`,
    /// drawn in the view's place, and `id`, which names it.
    private static let appliedModifiers = [
        "padding", "frame", "surface", "legibilityScrim", "skeleton", "concealed", "disabled", "privacySensitive",
        "a11y", "fallback", "id"
    ]
}
