import NamusSyntax

/// The items of a file's lists (spec 6.8), as formatting must keep them (6.1): for each list that holds items, the
/// production that holds it, its shape, and how many items of each kind it holds.
///
/// 6.6, 6.7 and 6.10 reorder items, so a census has no order. A file and its canonical form have the same census; a
/// printing that joins an item to the one before it, or splits one, has another.
struct ItemCensus {
    /// What a list is in a census: the production that holds it, its shape, and its items' kinds, counted.
    struct Key: Hashable {
        let holder: SyntaxKind
        let shape: ItemList.Shape
        let items: [SyntaxKind: Int]
    }

    /// Where two censuses first differ.
    struct Difference: Equatable {
        /// The first and last tokens of the first list, in the order of the file, whose items change; nil when that
        /// list is the file's own, or when only the other census holds a list.
        let tokens: ClosedRange<Int>?
    }

    /// One list: its key, and its first and last tokens, nil for the file's own list.
    private struct Entry {
        let key: Key
        let tokens: ClosedRange<Int>?
    }

    /// The lists that hold items, in the order of their first token.
    private let entries: [Entry]

    /// The census of the lists of `tree`.
    init(tree: LayoutTree, lists: Lists) {
        entries = lists.all.enumerated()
            .filter { !$0.element.items.isEmpty }
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map { _, list in
                let kinds = Dictionary(list.items.map { (tree.kind($0), 1) }, uniquingKeysWith: +)
                return Entry(key: Key(holder: tree.kind(list.owner), shape: list.shape, items: kinds),
                             tokens: list.shape == .file ? nil : list.start...list.end)
            }
    }

    /// Where `self` and `other` first differ: the first list of `self` that `other` holds no list like, each list of
    /// `other` standing for one of `self`; nil when they hold the same lists.
    func difference(from other: ItemCensus) -> Difference? {
        var unmatched = Dictionary(other.entries.map { ($0.key, 1) }, uniquingKeysWith: +)
        var first: Entry?
        for entry in entries {
            if let count = unmatched[entry.key], count > 0 {
                unmatched[entry.key] = count - 1
            } else if first == nil {
                first = entry
            }
        }
        if let first { return Difference(tokens: first.tokens) }
        return unmatched.values.contains { $0 > 0 } ? Difference(tokens: nil) : nil
    }
}
