import NamusSyntax

/// The tokens of a file that the canonical format leaves out, each a second spelling of one meaning (spec 6.2). One
/// function per item of 6.2 that removes text, so a change to one of them is made here and nowhere else.
///
/// What is left out never holds a comment (FP4): item 3 keeps an argument list that holds one, and a comment in a
/// source's type or between `try` and `await` stands inside an item, which is N1035 (6.8), so the file is refused
/// before anything is printed.
enum SecondSpellings {
    /// The tokens of `tree`, besides line ends and the end of the file, that are not printed.
    static func leftOut(in tree: LayoutTree, gaps: Gaps) -> [Int] {
        trailingCommas(in: tree) + emptyArgumentsBeforeABlock(in: tree, gaps: gaps) + sourceTypes(in: tree)
            + tryBeforeAwait(in: tree)
    }

    /// The brackets that close a CommaList.
    private static let closingBrackets: Set<Punctuator?> = [.closeParenthesis, .closeBracket, .greaterThan]

    /// Item 2: the trailing comma of each CommaList. A broken bracket list prints a comma after each element itself.
    private static func trailingCommas(in tree: LayoutTree) -> [Int] {
        tree.nodes.indices.filter { ProductionRule(tree.kind($0)).isCommaList }.compactMap { node in
            // A FunctionType's `)` is followed by its `->` and result type, so the closing bracket is the last one
            // among the node's own tokens.
            guard let closing = tree.childTokens(node).last(where: { closingBrackets.contains(tree.punctuator($0)) })
            else { return nil }
            let beforeClosing = tree.token(before: closing)
            return tree.punctuator(beforeClosing) == .comma ? beforeClosing : nil
        }
    }

    /// Item 3: an empty argument list before a call's block, `ScrollView() { … }`. A list that holds a comment stays,
    /// and the comment makes it break (6.5, 6.8).
    private static func emptyArgumentsBeforeABlock(in tree: LayoutTree, gaps: Gaps) -> [Int] {
        tree.nodes.indices.filter { tree.kind($0) == .viewCall }.flatMap { node -> [Int] in
            let children = tree.childNodes(node)
            guard children.contains(where: { tree.kind($0) == .callBlock }),
                  let arguments = children.first(where: { tree.kind($0) == .arguments }),
                  tree.childNodes(arguments).isEmpty,
                  !gaps.hasComments(after: tree.nodes[arguments].first, through: tree.nodes[arguments].last)
            else { return [] }
            return Array(tree.nodes[arguments].first...tree.nodes[arguments].last)
        }
    }

    /// Item 7: a source's written type and the `:` before it, `source x: loadable<T> = e`. The type is the one the
    /// source's endpoint gives (8.8.6); the formatter knows no endpoint, so it leaves out whatever type is written.
    private static func sourceTypes(in tree: LayoutTree) -> [Int] {
        tree.nodes.indices.filter { tree.kind($0) == .sourceMember }.flatMap { node -> [Int] in
            guard let type = tree.childNodes(node).first(where: { tree.kind($0) == .typeSpec }) else { return [] }
            let colon = tree.token(before: tree.nodes[type].first)
            guard tree.punctuator(colon) == .colon else { return [] }
            return Array(colon...tree.nodes[type].last)
        }
    }

    /// Item 8: a `try` directly before `await`, `try await E`; `await` alone marks a call that finishes later
    /// (8.11.2). `try?` stays.
    private static func tryBeforeAwait(in tree: LayoutTree) -> [Int] {
        tree.nodes.indices.filter { tree.kind($0) == .effectCall }.flatMap { node in
            tree.childTokens(node).filter { token in
                tree.text(token) == Keyword.try.rawValue && token + 1 < tree.tokens.count
                    && tree.text(token + 1) == Keyword.await.rawValue
            }
        }
    }
}
