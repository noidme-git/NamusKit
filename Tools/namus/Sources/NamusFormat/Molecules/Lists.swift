import NamusSyntax

/// A list of items (spec 6.8): the items directly inside one construct, from its first token to its last.
struct ItemList {
    /// How a list's items are laid out.
    enum Shape: Hashable {
        /// The file's imports and declarations.
        case file
        /// A block's items, each on its own lines, in `order`, with a member block's blank lines or any other list's.
        case lines(order: ItemOrder, memberBlankLines: Bool)
        /// A bracket list's elements (6.5).
        case bracket
        /// A clause list's elements (6.5): the elements of a clause, a `given` or `expect` line, or a match arm's
        /// patterns.
        case clause
        /// A view call's modifiers, each on its own line, in the order a runtime applies them (6.6).
        case modifiers
        /// A match arm's statements, from its `=>` to the next `case` or the match's `}`.
        case armStatements
    }

    /// The list's number, unique in the file.
    let id: Int
    /// How the items are laid out.
    let shape: Shape
    /// The node that holds the list.
    let owner: Int
    /// The items' nodes, in source order.
    let items: [Int]
    /// The list's first token: an opening brace or bracket, a clause's first word, an arm's `case` or `=>`, or a view
    /// call's last token before its modifiers; -1 for the file, which starts before its first token.
    let start: Int
    /// The list's last token: a closing brace or bracket, a clause list's last token, the next `case` or the match's
    /// `}` after an arm's statements, a view call's last modifier's last token, or the file's end.
    let end: Int
    /// The last token of the list's opening, which a broken bracket list's first line ends with: its opening
    /// bracket, or the `:` of an empty map, which stays beside its `[` (6.4) so that the map keeps it (FP2).
    let opening: Int

    /// Whether the list is a breakable list of 6.5: a bracket list or a clause list.
    var isBreakable: Bool { shape == .bracket || shape == .clause }
}

/// The lists of a file and their items.
struct Lists {
    /// Every list, by its number.
    private(set) var all: [ItemList] = []
    /// The numbers of the lists each node holds.
    private var held: [Int: [Int]] = [:]
    /// Whether each node is an item of a list.
    private(set) var isItem: [Bool]
    /// The breakable lists' numbers, in the order of their first token.
    private(set) var breakable: [Int] = []

    init(_ tree: LayoutTree) {
        isItem = Array(repeating: false, count: tree.nodes.count)
        for node in tree.nodes.indices {
            for list in Self.lists(heldBy: node, in: tree, numberedFrom: all.count) {
                held[node, default: []].append(list.id)
                for item in list.items { isItem[item] = true }
                all.append(list)
            }
        }
        breakable = all.filter(\.isBreakable).sorted { $0.start < $1.start }.map(\.id)
    }

    /// The file's list.
    var file: ItemList { all[0] }

    /// The lists the node at `index` holds.
    func lists(heldBy index: Int) -> [ItemList] {
        (held[index] ?? []).map { all[$0] }
    }

    /// The list of a block node: its items between its braces.
    func block(_ index: Int) -> ItemList? {
        lists(heldBy: index).first { if case .lines = $0.shape { true } else { false } }
    }

    /// The modifiers of a view call, when it has any.
    func modifiers(of index: Int) -> ItemList? {
        lists(heldBy: index).first { $0.shape == .modifiers }
    }

    /// A match arm's statements.
    func statements(ofArm index: Int) -> ItemList? {
        lists(heldBy: index).first { $0.shape == .armStatements }
    }

    /// The lists the node holds, by its production's rule, numbered from `firstID`.
    private static func lists(heldBy node: Int, in tree: LayoutTree, numberedFrom firstID: Int) -> [ItemList] {
        let children = tree.childNodes(node)
        let first = tree.nodes[node].first
        let last = tree.nodes[node].last
        func list(
            _ shape: ItemList.Shape, _ items: [Int], from start: Int, to end: Int, opening: Int? = nil, number: Int = 0
        ) -> ItemList {
            ItemList(
                id: firstID + number, shape: shape, owner: node, items: items, start: start, end: end,
                opening: opening ?? start)
        }
        switch ProductionRule(tree.kind(node)) {
        case .file:
            return [list(.file, children, from: -1, to: last)]
        case .lines(let order, let memberBlankLines):
            return [list(.lines(order: order, memberBlankLines: memberBlankLines), children, from: first, to: last)]
        case .bracketList:
            let isEmptyMap = tree.kind(node) == .mapLiteral && children.isEmpty
            return [list(.bracket, children, from: first, to: last, opening: isEmptyMap ? first + 1 : first)]
        case .clauseList:
            return [list(.clause, children, from: first, to: last)]
        case .viewCall:
            let modifiers = children.filter { tree.kind($0) == .modifier }
            guard let firstModifier = modifiers.first else { return [] }
            let callEnd = tree.token(before: tree.content(firstModifier).lowerBound)
            return [list(.modifiers, modifiers, from: callEnd, to: last)]
        case .matchArm:
            let patterns = children.filter { tree.kind($0) == .pattern }
            guard let lastPattern = patterns.last,
                  let body = children.first(where: { tree.kind($0) == .armBody }) else { return [] }
            var end = tree.nodes[body].last + 1
            if end < tree.tokens.count, tree.isNewline(end) { end += 1 }
            return [
                list(.clause, patterns, from: first, to: tree.content(lastPattern).upperBound),
                list(.armStatements, tree.childNodes(body), from: tree.nodes[body].first - 1,
                     to: min(end, tree.tokens.count - 1), number: 1)
            ]
        case .oneLineList, .inlineBlock, .tokens:
            return []
        }
    }
}
