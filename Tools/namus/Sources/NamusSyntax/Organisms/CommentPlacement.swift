/// Where a comment may stand (spec 6.8): the comments a formatter can't place, which are N1035.
///
/// A comment stands in the innermost list whose first and last tokens are around it. If it lies inside an item of
/// that list, and in no list within the item, it stands inside an expression, a type or a header, and nothing
/// places it. A doc comment stands only on its own lines directly above a declaration, a member, a field, an
/// enumeration case or a parameter.
enum CommentPlacement {
    /// The comments of `tree` that 6.8 refuses, as N1035, in the order of the file.
    static func misplacedComments(in tree: SyntaxTree) -> [SyntaxTree.ReadingError] {
        var found: [SyntaxTree.ReadingError] = []
        for (index, token) in tree.lexed.tokens.enumerated() {
            for (place, trivia) in token.leadingTrivia.enumerated() {
                let misplaced: Bool
                switch trivia.kind {
                case .lineComment:
                    misplaced = isInsideItem(before: index, in: tree)
                case .docComment:
                    misplaced = isInsideItem(before: index, in: tree)
                        || !documents(token.leadingTrivia, from: place, before: index, in: tree)
                default:
                    continue
                }
                guard misplaced else { continue }
                let diagnostic = Diagnostic(
                    .misplacedComment, file: tree.source.path, at: .span(tree.source.span(trivia.range)),
                    rule: "6.8", found: String(decoding: tree.source.bytes[trivia.range], as: UTF8.self),
                    message: trivia.kind == .docComment
                        ? "A doc comment stands on its own lines, directly above the declaration, member, field, "
                            + "case or parameter it documents, with no blank line between."
                        : "A comment where the formatter can't keep it. Move it to its own line above the item.")
                found.append(SyntaxTree.ReadingError(diagnostic: diagnostic, detectionPoint: trivia.range.lowerBound))
            }
        }
        return found
    }

    /// Whether a comment just before the token at `index` lies inside an item of its list.
    private static func isInsideItem(before index: Int, in tree: SyntaxTree) -> Bool {
        var child = SyntaxTree.Element.token(index)
        var node = tree.tokenParents[index]
        while node >= 0 {
            if let list = listTokens(of: node, in: tree), list.lowerBound < index, index <= list.upperBound {
                guard case .node(let item) = child, isItem(item, of: node, in: tree) else { return false }
                let content = contentTokens(of: item, in: tree)
                return content.lowerBound < index && index <= content.upperBound
            }
            child = .node(node)
            node = tree.nodeParents[node]
        }
        return false
    }

    /// The first and last tokens of the list the node at `index` holds, or nil when it holds none (6.8's table).
    private static func listTokens(of index: Int, in tree: SyntaxTree) -> ClosedRange<Int>? {
        let node = tree.nodes[index]
        switch node.kind {
        case .file:
            return -1...tree.lexed.tokens.count
        case .memberBlock, .block, .functionBlock, .propertyBlock, .callBlock, .fieldBlock, .caseBlock, .alertBlock,
             .exampleBlock, .armBlock, .parameters, .arguments, .payloadFields, .listLiteral, .mapLiteral, .clause:
            return node.tokens
        case .armBody:
            // From the `=>` to the next `case` or the match's `}`.
            var end = node.tokens.upperBound + 1
            if end < tree.lexed.tokens.count, tree.lexed.tokens[end].kind == .newline { end += 1 }
            return (node.tokens.lowerBound - 1)...min(end, tree.lexed.tokens.count - 1)
        case .viewCall:
            // The modifiers: from the last token of the call's arguments or block to the end of its last modifier.
            guard let first = tree.elements[node.children].first(where: { isModifier($0, in: tree) }),
                  case .node(let modifier) = first else { return nil }
            return (tree.nodes[modifier].tokens.lowerBound - 1)...node.tokens.upperBound
        default:
            return nil
        }
    }

    /// Whether the node at `item` is an item of the list the node at `list` holds.
    private static func isItem(_ item: Int, of list: Int, in tree: SyntaxTree) -> Bool {
        tree.nodes[list].kind != .viewCall || tree.nodes[item].kind == .modifier
    }

    /// Whether `element` is a modifier node.
    private static func isModifier(_ element: SyntaxTree.Element, in tree: SyntaxTree) -> Bool {
        guard case .node(let index) = element else { return false }
        return tree.nodes[index].kind == .modifier
    }

    /// The first and last tokens of the node at `index` that are not line ends: a modifier's line end before it
    /// and an import's after it don't hold a comment inside the item.
    private static func contentTokens(of index: Int, in tree: SyntaxTree) -> ClosedRange<Int> {
        let tokens = tree.lexed.tokens
        var range = tree.nodes[index].tokens
        while range.lowerBound < range.upperBound, tokens[range.lowerBound].kind == .newline {
            range = (range.lowerBound + 1)...range.upperBound
        }
        while range.lowerBound < range.upperBound, tokens[range.upperBound].kind == .newline {
            range = range.lowerBound...(range.upperBound - 1)
        }
        return range
    }

    /// Whether the doc comment at `place` in `trivia`, the ignored text before the token at `index`, documents
    /// what follows: it stands on its own line, only line ends, white space and more doc comments come between
    /// it and the token, with no blank line, and the token starts a declaration, a member, a field, an enumeration
    /// case or a parameter.
    private static func documents(_ trivia: [Trivia], from place: Int, before index: Int, in tree: SyntaxTree)
        -> Bool {
        guard isOwnLine(trivia[place].range.lowerBound, in: tree.source.bytes) else { return false }
        var lineEnds = 0
        for following in trivia[(place + 1)...] {
            switch following.kind {
            case .whitespace: continue
            case .lineTerminator: lineEnds += 1
            case .docComment: lineEnds = 0
            case .lineComment: return false
            }
            if lineEnds > 1 { return false }
        }
        return lineEnds == 1 && startsDocumentedItem(index, in: tree)
    }

    /// Whether only spaces and tabs come before `offset` on its line.
    private static func isOwnLine(_ offset: Int, in bytes: [UInt8]) -> Bool {
        var start = offset
        while start > 0 {
            switch bytes[start - 1] {
            case ASCII.space, ASCII.tab: start -= 1
            case ASCII.lineFeed, ASCII.carriageReturn: return true
            default: return false
            }
        }
        return true
    }

    /// Whether the token at `index` is the first token of a declaration, a member, a field, an enumeration case or
    /// a parameter.
    private static func startsDocumentedItem(_ index: Int, in tree: SyntaxTree) -> Bool {
        var node = tree.tokenParents[index]
        while node >= 0, tree.nodes[node].tokens.lowerBound == index {
            let parent = tree.nodeParents[node]
            switch tree.nodes[node].kind {
            case .field, .enumCase, .parameter, .slotParameter:
                return true
            case .importDeclaration, .file:
                return false
            default:
                if parent >= 0, [.file, .memberBlock].contains(tree.nodes[parent].kind) { return true }
            }
            node = parent
        }
        return false
    }
}
