import NamusSyntax

/// Which members each declaration takes, and how many (spec 5.4): one place for the table, so a member is
/// allowed or refused the same way wherever it stands.
enum MemberTable {
    /// The declarations that take a member, and whether they take at most one of it.
    struct Row: Sendable {
        /// The declarations that take the member.
        let takenBy: Set<DeclarationKind>
        /// Whether a declaration takes at most one of it.
        let atMostOne: Bool
    }

    private static let viewHolders: Set<DeclarationKind> = [.screen, .component, .model]

    /// The table of 5.4.
    static let rows: [MemberKind: Row] = [
        .property: Row(takenBy: [.screen, .app, .package], atMostOne: false),
        .uses: Row(takenBy: viewHolders.union([.function]), atMostOne: true),
        .may: Row(takenBy: viewHolders, atMostOne: true),
        .must: Row(takenBy: viewHolders.union([.function, .prompt]), atMostOne: false),
        .never: Row(takenBy: viewHolders.union([.function, .prompt]), atMostOne: false),
        .needs: Row(takenBy: [.app, .package], atMostOne: true),
        .example: Row(takenBy: viewHolders.union([.function, .prompt]), atMostOne: false),
        .event: Row(takenBy: [.component], atMostOne: false),
        .source: Row(takenBy: viewHolders, atMostOne: false),
        .derived: Row(takenBy: viewHolders, atMostOne: false),
        .action: Row(takenBy: viewHolders, atMostOne: false),
        .state: Row(takenBy: viewHolders.union([.app]), atMostOne: false),
        .persistedState: Row(takenBy: [.app], atMostOne: false),
        .handler: Row(takenBy: [.screen, .component], atMostOne: false),
        .alert: Row(takenBy: [.screen, .component], atMostOne: false),
        .preview: Row(takenBy: [.screen, .component], atMostOne: false),
        .body: Row(takenBy: [.screen], atMostOne: true),
        .toolbar: Row(takenBy: [.screen], atMostOne: true),
        .bottom: Row(takenBy: [.screen], atMostOne: true),
        .view: Row(takenBy: [.component], atMostOne: true),
        .says: Row(takenBy: viewHolders.union([.function]), atMostOne: true),
        .gen: Row(takenBy: viewHolders.union([.function]), atMostOne: true),
        .instructions: Row(takenBy: [.prompt], atMostOne: true),
        .asks: Row(takenBy: [.prompt], atMostOne: true),
        .limits: Row(takenBy: [.prompt], atMostOne: true),
        .entry: Row(takenBy: [.app, .package], atMostOne: false),
        .statement: Row(takenBy: [.function], atMostOne: false)
    ]

    /// The members a `gen` region never holds: a person writes them, outside the region.
    static let keptOutOfGenRegions: Set<MemberKind> = [.uses, .may, .must, .never, .example, .says, .gen]

    /// What the member `node` of a member block or a function block is, with `tree` to read its words.
    static func kind(of node: SyntaxNode, in tree: SyntaxTree) -> MemberKind? {
        if let kind = byNode[node.kind] { return kind }
        let word = node.tokens.first.map(tree.text) ?? ""
        switch node.kind {
        case .clause: return clauseKinds[word]
        case .stateMember: return word == "persist" ? .persistedState : .state
        case .regionMember: return regionKinds[word]
        case .promptText: return word == "asks" ? .asks : .instructions
        case .error: return nil
        default: return node.parent?.kind == .functionBlock ? .statement : .view
        }
    }

    private static let byNode: [SyntaxKind: MemberKind] = [
        .property: .property, .example: .example, .eventMember: .event, .sourceMember: .source,
        .derivedMember: .derived, .actionMember: .action, .onHandler: .handler, .alertMember: .alert,
        .previewMember: .preview, .says: .says, .genRegion: .gen, .entry: .entry
    ]
    private static let clauseKinds: [String: MemberKind] = [
        "uses": .uses, "may": .may, "must": .must, "never": .never, "needs": .needs, "limits": .limits
    ]
    private static let regionKinds: [String: MemberKind] = ["body": .body, "toolbar": .toolbar, "bottom": .bottom]
}
