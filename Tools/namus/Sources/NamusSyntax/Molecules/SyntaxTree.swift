/// A source file read into a syntax tree (spec chapter 5): every token of the file, with the ignored text before it,
/// under the node of the production that holds it.
///
/// The tree is lossless: ``printed`` walks it and gives back the file's bytes exactly, whatever the file holds,
/// errors included. Reading never fails: a file with errors still gives a whole tree, where the tokens the parser
/// skipped stand in ``SyntaxKind/error`` nodes, and ``errors`` says what is wrong.
///
/// ```swift
/// let tree = Parser.parse(SourceFile(path: "Home.nms", text: "screen Home() {\n  title: \"Home\"\n}\n"))
/// tree.root.kind                  // .file
/// tree.errors                     // []
/// tree.printed == tree.source.bytes  // true
/// ```
public struct SyntaxTree: Sendable {
    /// A syntax error, with where reading found it (4.6).
    struct ReadingError: Sendable {
        /// The error.
        let diagnostic: Diagnostic
        /// The byte offset where reading found it.
        let detectionPoint: Int
    }

    /// One node: its kind, its children's run in ``elements``, and the indexes of its first and last tokens.
    struct Node: Sendable {
        let kind: SyntaxKind
        let children: Range<Int>
        let tokens: ClosedRange<Int>
    }

    /// A child of a node: another node, or a token, by index.
    enum Element: Hashable, Sendable {
        case node(Int)
        case token(Int)
    }

    /// The file and its tokens, as the lexer read them.
    public let lexed: LexedFile
    /// The nodes; the last is the root.
    let nodes: [Node]
    /// The children of every node, each node's in one run.
    let elements: [Element]
    /// Each node's parent, or -1 for the root.
    let nodeParents: [Int]
    /// Each token's parent node.
    let tokenParents: [Int]
    /// The syntax errors, in the order the parser found them.
    let syntaxErrors: [ReadingError]

    init(lexed: LexedFile, nodes: [Node], elements: [Element], syntaxErrors: [ReadingError]) {
        self.lexed = lexed
        self.nodes = nodes
        self.elements = elements
        self.syntaxErrors = syntaxErrors
        var nodeParents = Array(repeating: -1, count: nodes.count)
        var tokenParents = Array(repeating: -1, count: lexed.tokens.count)
        for (index, node) in nodes.enumerated() {
            for element in elements[node.children] {
                switch element {
                case .node(let child): nodeParents[child] = index
                case .token(let token): tokenParents[token] = index
                }
            }
        }
        self.nodeParents = nodeParents
        self.tokenParents = tokenParents
    }

    /// The same tree with `errors` found after parsing, such as misplaced comments (6.8).
    func adding(_ errors: [ReadingError]) -> SyntaxTree {
        SyntaxTree(lexed: lexed, nodes: nodes, elements: elements, syntaxErrors: syntaxErrors + errors)
    }

    /// The file read.
    public var source: SourceFile { lexed.source }

    /// The root: a ``SyntaxKind/file`` node that holds every token of the file.
    public var root: SyntaxNode { SyntaxNode(tree: self, index: nodes.count - 1) }

    /// The file's lexical and syntax errors, the first error first (4.6): by detection point, and of two found at
    /// the same point, the one with the lower code. Empty when the file reads under both grammars.
    ///
    /// The first is the error a compiler and a formatter must report first. The others are what reading found
    /// after it: the lexer's first error, and the syntax errors the parser found after recovering. A formatter
    /// refuses a file that has any.
    public var errors: [Diagnostic] {
        var found = syntaxErrors
        if let stop = lexed.stop {
            found.append(ReadingError(diagnostic: stop.error, detectionPoint: stop.detectionPoint))
        }
        return found
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.detectionPoint != rhs.element.detectionPoint {
                    return lhs.element.detectionPoint < rhs.element.detectionPoint
                }
                if lhs.element.diagnostic.code.number != rhs.element.diagnostic.code.number {
                    return lhs.element.diagnostic.code.number < rhs.element.diagnostic.code.number
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element.diagnostic)
    }

    /// The error a compiler and a formatter report first for the file (2.3, 4.6), or nil when it has none.
    public var firstError: Diagnostic? { errors.first }

    /// What a compiler reports for the file from reading it: its first error (``firstError``) alone when it has a
    /// lexical or syntax error, and otherwise its value checks (4.1), which a formatter doesn't report.
    ///
    /// The first error alone, because a list of diagnostics is ordered by span (7.4), which isn't the order errors
    /// are found in: an unclosed bracket is found at the end of the file but points at the bracket, so it would come
    /// before a syntax error found earlier, which 2.3 says comes first. After a syntax error a compiler may stop
    /// reporting for the file (2.3), as this does.
    public var diagnostics: [Diagnostic] {
        firstError.map { [$0] } ?? lexed.valueChecks
    }

    /// The bytes the tree prints: each token's ignored text and then the token, in the order the tree holds them.
    /// They are the file's bytes exactly.
    public var printed: [UInt8] {
        let bytes = source.bytes
        var printed: [UInt8] = []
        printed.reserveCapacity(bytes.count)
        var pending: [Element] = [.node(nodes.count - 1)]
        while let element = pending.popLast() {
            switch element {
            case .node(let index):
                pending.append(contentsOf: elements[nodes[index].children].reversed())
            case .token(let index):
                let token = lexed.tokens[index]
                for trivia in token.leadingTrivia {
                    printed += bytes[trivia.range]
                }
                printed += bytes[token.range]
            }
        }
        return printed
    }
}

/// A node of a ``SyntaxTree``: the production it stands for, and the tokens and nodes it holds.
public struct SyntaxNode: Sendable {
    /// The tree the node belongs to.
    let tree: SyntaxTree
    /// The node's index in the tree: the same node always has the same index, and no two nodes of a tree share one.
    package let index: Int

    /// The production the node stands for.
    public var kind: SyntaxKind { tree.nodes[index].kind }

    /// The node's children in source order: nodes, and the tokens that stand directly in this node.
    public var children: [SyntaxElement] {
        tree.elements[tree.nodes[index].children].map { element in
            switch element {
            case .node(let child): .node(SyntaxNode(tree: tree, index: child))
            case .token(let token): .token(tree.lexed.tokens[token])
            }
        }
    }

    /// The node that holds this one, or nil for the root.
    public var parent: SyntaxNode? {
        let parent = tree.nodeParents[index]
        return parent < 0 ? nil : SyntaxNode(tree: tree, index: parent)
    }

    /// Every token under the node, in source order.
    public var tokens: [Token] { Array(tree.lexed.tokens[tree.nodes[index].tokens]) }

    /// From the start of the node's first token to the end of its last, without the ignored text before it.
    public var span: SourceSpan {
        let tokens = tree.nodes[index].tokens
        let start = tree.lexed.tokens[tokens.lowerBound].range.lowerBound
        return tree.source.span(start..<tree.lexed.tokens[tokens.upperBound].range.upperBound)
    }

    /// The source text of ``span``: the node's tokens and the ignored text between them.
    public var text: String { String(decoding: tree.source.bytes[span.range], as: UTF8.self) }
}

/// A child of a ``SyntaxNode``: a node, or a token that stands directly in it.
public enum SyntaxElement: Sendable {
    /// A node.
    case node(SyntaxNode)
    /// A token, with the ignored text before it.
    case token(Token)
}
