import NamusSyntax

/// Where each comment of a file attaches (spec 6.8): the file's header, an item's leading comments, a list's dangling
/// comments, or the end of the line that holds a token.
///
/// A comment stands in the innermost list around it. An own-line comment leads the next item of its list, or dangles
/// after its last item; before the first item of the file it may be the header (rule 1). A trailing comment after
/// `{`, an arm's `=>` or an opening bracket leads the first item after it (rule 4); after a view call's last token,
/// when modifiers follow, it stays on that token's line (rule 5); after any other token it ends the last line of the
/// innermost item that ends there, or at the `,` after it (rule 6). A comment no rule places is misplaced (N1035).
struct Attachments {
    /// The file's header: the comments that print first, before one blank line.
    private(set) var header: [Comment] = []
    /// Each item's leading comments, by node.
    private(set) var leading: [Int: [Comment]] = [:]
    /// Each list's dangling comments, by the list's number.
    private(set) var dangling: [Int: [Comment]] = [:]
    /// The comments that end the line holding a token, by token.
    private(set) var trailing: [Int: [Comment]] = [:]
    /// The first comment no rule places, if any.
    private(set) var misplaced: Comment?

    init(tree: LayoutTree, lists: Lists, gaps: Gaps) {
        var previous = -1
        for token in tree.tokens.indices where !tree.isNewline(token) {
            defer { previous = token }
            let gap = gaps[token]
            guard gap.hasComments else { continue }
            let list = Self.innermostList(after: previous, before: token, in: tree, lists: lists)
            if let comment = gap.trailing {
                attachTrailing(comment, after: previous, before: token, in: list, tree: tree, lists: lists)
            }
            guard !gap.ownLine.isEmpty else { continue }
            if Self.isInsideItem(of: list, after: previous, before: token, in: tree) {
                misplaced = misplaced ?? gap.ownLine[0]
            } else if list.shape == .file, list.items.first.map({ tree.content($0).lowerBound == token }) == true {
                attachHeader(gap, before: list.items[0])
            } else {
                for comment in gap.ownLine { attach(comment, before: token, in: list, tree: tree) }
            }
        }
    }

    /// Whether the source had a blank line before `item` (6.6): before its first leading comment, or before it.
    func hasBlankLine(before item: Int, in tree: LayoutTree, gaps: Gaps) -> Bool {
        if let first = leading[item]?.first { return first.blankBefore }
        return gaps[tree.content(item).lowerBound].blankBeforeToken
    }

    /// Attaches a trailing comment, after the token `previous`, by rules 4, 5 and 6.
    private mutating func attachTrailing(
        _ comment: Comment, after previous: Int, before token: Int, in list: ItemList, tree: LayoutTree, lists: Lists
    ) {
        let opening = tree.punctuator(previous) == .openBrace
            || previous == list.start && (list.shape == .bracket || list.shape == .armStatements)
        if opening {
            attach(comment, before: token, in: list, tree: tree)
        } else if list.shape == .modifiers, previous == list.start {
            trailing[previous, default: []].append(comment)
        } else {
            let end = tree.punctuator(previous) == .comma ? tree.token(before: previous) : previous
            if Self.itemEnding(at: end, in: tree, lists: lists) != nil, !Self.isInsideItem(
                of: list, after: previous, before: token, in: tree) {
                trailing[end, default: []].append(comment)
            } else {
                misplaced = misplaced ?? comment
            }
        }
    }

    /// Attaches `comment` as a leading comment of the next item of `list` that starts at `token` or after it, or as
    /// one of the list's dangling comments when none does.
    private mutating func attach(_ comment: Comment, before token: Int, in list: ItemList, tree: LayoutTree) {
        if let item = list.items.first(where: { tree.content($0).lowerBound >= token }) {
            leading[item, default: []].append(comment)
        } else {
            dangling[list.id, default: []].append(comment)
        }
    }

    /// Splits the comments before the file's first item (rule 1): those up to the last blank line before the item
    /// are the header, and the rest lead the item. With no blank line after any of them, they all lead it.
    private mutating func attachHeader(_ gap: Gap, before item: Int) {
        let comments = gap.ownLine
        let blankAfter = comments.indices.map { index in
            index + 1 < comments.count ? comments[index + 1].blankBefore : gap.blankBeforeToken
        }
        let headerCount = (blankAfter.lastIndex(of: true) ?? -1) + 1
        header = Array(comments[..<headerCount])
        if headerCount < comments.count { leading[item, default: []] += comments[headerCount...] }
    }

    /// The innermost list around the gap between the tokens `previous` and `token`: of the lists the nodes above
    /// `previous` hold, the first whose first token is at `previous` or before and whose last token is at `token` or
    /// after. Lists are walked from `previous` because an arm's statements and a call's modifiers start at a token
    /// of the node that holds them.
    private static func innermostList(after previous: Int, before token: Int, in tree: LayoutTree,
                                      lists: Lists) -> ItemList {
        guard previous >= 0 else { return lists.file }
        var node = tree.tokenParents[previous]
        while node >= 0 {
            if let list = lists.lists(heldBy: node).first(where: { $0.start <= previous && token <= $0.end }) {
                return list
            }
            node = tree.nodes[node].parent
        }
        return lists.file
    }

    /// Whether the gap between `previous` and `token` lies inside an item of `list`: it stands inside an expression,
    /// a type or a header, which no rule places.
    private static func isInsideItem(of list: ItemList, after previous: Int, before token: Int,
                                     in tree: LayoutTree) -> Bool {
        list.items.contains { item in
            let content = tree.content(item)
            return content.lowerBound <= previous && token <= content.upperBound
        }
    }

    /// The innermost item whose last token is `token`, if any.
    private static func itemEnding(at token: Int, in tree: LayoutTree, lists: Lists) -> Int? {
        var node = tree.tokenParents[token]
        while node >= 0, tree.content(node).upperBound == token {
            if lists.isItem[node] { return node }
            node = tree.nodes[node].parent
        }
        return nil
    }
}
