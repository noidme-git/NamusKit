import NamusSyntax

/// The counts of 8.12 that a project's declarations and their members can break, found at step 5 (spec 8.12): the
/// project's screens and its endpoints with a `backend`; in one file, its endpoints with a `backend` and its `type`
/// and `enum` declarations, which lower into one `types` map; a screen's or a component's parameters; a screen's
/// members of each kind and its `toolbar`'s view statements; and the manifest's states, entries and `needs`.
///
/// Too many is N0110 at the first token of the first item past the bound, with the items in the order of 7.4, such
/// as the word `tab` of a seventh tab. A manifest with one tab is N0110 at the app's name. The bounds of an
/// endpoint's parameters are found at step 3, by the check of the endpoint.
enum DeclarationCounts {
    /// What a bound counts.
    private enum Counted: Hashable {
        /// The screens of the project.
        case screens
        /// The endpoints with a `backend` of the project.
        case backendEndpoints
        /// The endpoints with a `backend` of one file.
        case backendEndpointsOfAFile
        /// The `type` and `enum` declarations of one file.
        case typesOfAFile
        /// The parameters of a screen or a component.
        case parameters
        /// One screen's members of a kind.
        case screenMembers(MemberKind)
        /// The view statements of one screen's `toolbar`.
        case toolbarViews
        /// The manifest's `state` members, `persist state` included.
        case appStates
        /// The manifest's entries of a word.
        case entries(String)
        /// The names of the manifest's `needs`.
        case needs
    }

    /// A bound of a count: at most `most`; and what holds the items and what they are, for the message.
    private struct Bound {
        /// The most items.
        let most: Int
        /// What holds them, such as "A project".
        let holder: String
        /// What they are, such as "screens".
        let what: String

        init(_ most: Int, _ holder: String, _ what: String) {
            self.most = most
            self.holder = holder
            self.what = what
        }
    }

    /// The bound of each count: the one table of N0110 for a count of declarations or members.
    private static let bounds: [Counted: Bound] = [
        .screens: Bound(300, "A project", "screens"),
        .backendEndpoints: Bound(256, "A project", "endpoints with a `backend`"),
        .backendEndpointsOfAFile: Bound(64, "A library file", "endpoints with a `backend`"),
        .typesOfAFile: Bound(64, "A library file", "`type` and `enum` declarations together"),
        .parameters: Bound(16, "A screen or a component", "parameters"),
        .screenMembers(.state): Bound(64, "A screen", "`state` members"),
        .screenMembers(.source): Bound(16, "A screen", "`source` members"),
        .screenMembers(.alert): Bound(16, "A screen", "`alert` members"),
        .screenMembers(.action): Bound(32, "A screen", "`action` members"),
        .toolbarViews: Bound(6, "A `toolbar`", "view statements"),
        .appStates: Bound(128, "The manifest", "`state` members"),
        .entries(EntryWord.tab.rawValue): Bound(6, "The manifest", "`tab` entries"),
        .entries(EntryWord.backend.rawValue): Bound(16, "The manifest", "`backend` entries"),
        .entries(EntryWord.link.rawValue): Bound(64, "The manifest", "`link` entries"),
        .entries("deepLink"): Bound(64, "The manifest", "`deepLink` entries"),
        .needs: Bound(128, "The manifest", "names in `needs`")
    ]

    /// The kinds of a screen's members that have a bound, in the order they are checked.
    private static let boundedMembers: [MemberKind] = [.state, .source, .alert, .action]

    /// The entry words of the manifest, in the order they are checked.
    private static let entryWords = [EntryWord.tab.rawValue, EntryWord.backend.rawValue, EntryWord.link.rawValue,
                                     "deepLink"]

    /// An item that a bound counts: its file, and the first token of the construct that gives it.
    private struct Item {
        /// The item's file.
        let file: String
        /// The first token of the construct that gives it.
        let span: SourceSpan

        /// The item that `node` of `tree` gives, or nil for a node with no token.
        init?(_ node: SyntaxNode, in tree: SyntaxTree) {
            guard let first = node.tokens.first else { return nil }
            file = tree.source.path
            span = tree.span(first)
        }
    }

    /// Reports N0110 for each count of `project`'s declarations and members past its bound.
    static func check(_ project: ReadProject, into findings: inout Findings) {
        var screens: [Item] = []
        var backendEndpoints: [Item] = []
        for tree in project.sources {
            var fileEndpoints: [Item] = []
            var fileTypes: [Item] = []
            for node in tree.root.declarations {
                guard let item = Item(node, in: tree) else { continue }
                switch DeclarationKind(node.kind) {
                case .screen?:
                    screens.append(item)
                    atMost(.parameters, items(node.node(.parameters)?.nodes ?? [], in: tree), &findings)
                    screenMembers(of: node, in: tree, &findings)
                case .component?:
                    atMost(.parameters, items(node.node(.parameters)?.nodes ?? [], in: tree), &findings)
                case .endpoint? where node.endpointKind(in: tree) == .backend:
                    fileEndpoints.append(item)
                case .record?, .enumeration?:
                    fileTypes.append(item)
                case .app?:
                    manifest(node, in: tree, &findings)
                default:
                    break
                }
            }
            atMost(.backendEndpointsOfAFile, fileEndpoints, &findings)
            atMost(.typesOfAFile, fileTypes, &findings)
            backendEndpoints += fileEndpoints
        }
        atMost(.screens, screens, &findings)
        atMost(.backendEndpoints, backendEndpoints, &findings)
    }

    /// A screen's members of each bounded kind, and its `toolbar`'s view statements.
    private static func screenMembers(of screen: SyntaxNode, in tree: SyntaxTree, _ findings: inout Findings) {
        let members = screen.node(.memberBlock)?.nodes ?? []
        for kind in boundedMembers {
            atMost(.screenMembers(kind), items(members.filter { MemberTable.kind(of: $0, in: tree) == kind }, in: tree),
                   &findings)
        }
        let toolbars = members.filter { MemberTable.kind(of: $0, in: tree) == .toolbar }
        atMost(.toolbarViews, items(toolbars.flatMap { $0.node(.block)?.nodes ?? [] }, in: tree), &findings)
    }

    /// The manifest's states, its entries of each word, and the names of its `needs`. A manifest with one tab is
    /// N0110 at the app's name: one with tabs has 2 to 6.
    private static func manifest(_ app: SyntaxNode, in tree: SyntaxTree, _ findings: inout Findings) {
        let members = app.node(.memberBlock)?.nodes ?? []
        atMost(.appStates, items(members.filter { $0.kind == .stateMember }, in: tree), &findings)
        let entries = members.filter { $0.kind == .entry }
        for word in entryWords {
            atMost(.entries(word), items(entries.filter { $0.ownTokens.first.map(tree.text) == word }, in: tree),
                   &findings)
        }
        if entries.count(where: { $0.ownTokens.first.map(tree.text) == EntryWord.tab.rawValue }) == 1,
           let name = app.declaredName(in: tree) {
            findings.report(Diagnostic(.outOfRange, file: tree.source.path, at: .span(tree.span(name)), rule: "8.12",
                                       message: "A manifest with tabs has 2 to 6 of them. Add one, or use `root`."),
                            at: .intermediateRepresentation)
        }
        let needs = members.filter { MemberTable.kind(of: $0, in: tree) == .needs }
        atMost(.needs, items(needs.flatMap { $0.nodes.filter { $0.kind == .qualifiedName } }, in: tree), &findings)
    }

    /// The items `nodes` of `tree` give, in source order.
    private static func items(_ nodes: [SyntaxNode], in tree: SyntaxTree) -> [Item] {
        nodes.compactMap { Item($0, in: tree) }
    }

    /// N0110 at the first item past the bound of `counted`, when `items` are more than it.
    private static func atMost(_ counted: Counted, _ items: [Item], _ findings: inout Findings) {
        guard let bound = bounds[counted], items.count > bound.most else { return }
        let past = items[bound.most]
        findings.report(Diagnostic(.outOfRange, file: past.file, at: .span(past.span), rule: "8.12",
                                   message: "\(bound.holder) has at most \(bound.most) \(bound.what), and this is "
                                       + "one past them."),
                        at: .intermediateRepresentation)
    }
}
