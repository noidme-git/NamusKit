import Foundation
import NamusTestSupport
import Testing
@testable import NamusSyntax

/// Properties of reading any file into a tree: reading always ends, within a fixed budget of cases and time, on any
/// bytes, on any run of tokens, on valid files broken by small edits, at the deepest nesting a file may have and on
/// a construct repeated to the size limit. The tree holds every token of the file once, in order, under nodes whose
/// token ranges are exactly the tokens under them, so printing it gives back the input; a tree with no errors has no
/// error node; every diagnostic has a span in the file; and no error is recorded twice.
@Suite(.timeLimit(.minutes(1)))
struct ParserPropertyTests {
    private static let cases = 3_000

    // MARK: - The properties

    /// What is wrong with the tree `bytes` read into, or nil when every property holds.
    private static func violation(_ bytes: [UInt8]) -> String? {
        violation(Parser.parse(SourceFile(path: "Any.nms", bytes: bytes)))
    }

    /// What is wrong with `tree`, read from a file named `Any.nms`, or nil when every property holds.
    private static func violation(_ tree: SyntaxTree) -> String? {
        let bytes = tree.source.bytes
        guard tree.printed == bytes else { return "printing doesn't give back the input" }
        guard tree.nodes.last?.kind == .file, tree.nodeParents.last == -1 else { return "the root is no file node" }
        guard parentsAgree(tree) else { return "a node's child names another parent" }
        if let problem = shapeProblem(tree) { return problem }
        if tree.errors.isEmpty, tree.nodes.contains(where: { $0.kind == .error }) {
            return "an error node in a tree with no errors"
        }
        for diagnostic in tree.errors + tree.diagnostics {
            guard diagnostic.file == "Any.nms", case .span(let span)? = diagnostic.location else {
                return "\(diagnostic.code) has no span in the file"
            }
            guard span.start <= span.end, span.end <= bytes.count, tree.source.span(span.range) == span else {
                return "\(diagnostic.code) has the span \(span)"
            }
        }
        var recorded: Set<String> = []
        for error in tree.errors where !recorded.insert(written(error)).inserted {
            return "\(written(error)) is recorded twice"
        }
        return nil
    }

    /// One step of the walk over a tree.
    private enum Step {
        case enter(Int)
        case token(Int)
        case exit(Int)
    }

    /// Whether every child of every node, node or token, names that node as its parent.
    private static func parentsAgree(_ tree: SyntaxTree) -> Bool {
        tree.nodes.indices.allSatisfy { node in
            tree.elements[tree.nodes[node].children].allSatisfy { element in
                switch element {
                case .node(let child): tree.nodeParents[child] == node
                case .token(let token): tree.tokenParents[token] == node
                }
            }
        }
    }

    /// What is wrong with the shape of `tree`, or nil when it is a tree over every token of the file, once and in
    /// order, from its root, each node over exactly the tokens under it. The walk keeps its own stack, so a tree of
    /// any depth is checked.
    private static func shapeProblem(_ tree: SyntaxTree) -> String? {
        let root = tree.nodes.count - 1
        var visited = Array(repeating: false, count: tree.nodes.count)
        var firstToken = Array(repeating: 0, count: tree.nodes.count)
        var nextToken = 0
        var pending: [Step] = [.enter(root)]
        while let step = pending.popLast() {
            switch step {
            case .enter(let node):
                guard !visited[node] else { return "node \(node) is reached twice" }
                visited[node] = true
                firstToken[node] = nextToken
                pending.append(.exit(node))
                pending += tree.elements[tree.nodes[node].children].reversed().map { element in
                    switch element {
                    case .node(let child): .enter(child)
                    case .token(let token): .token(token)
                    }
                }
            case .token(let token):
                guard token == nextToken else { return "token \(token) stands where token \(nextToken) belongs" }
                nextToken += 1
            case .exit(let node):
                guard nextToken > firstToken[node], tree.nodes[node].tokens == firstToken[node]...(nextToken - 1) else {
                    return "node \(node) (\(tree.nodes[node].kind)) doesn't hold the tokens it claims"
                }
            }
        }
        guard nextToken == tree.lexed.tokens.count else {
            return "the tree holds \(nextToken) of \(tree.lexed.tokens.count) tokens"
        }
        return visited.allSatisfy { $0 } ? nil : "a node lies outside the tree"
    }

    // MARK: - Inputs

    /// Pieces of a token run: every keyword, every punctuator but the brackets, names, literals, line ends and
    /// comments.
    private static let pieces: [String] = {
        let brackets: Set<Punctuator> = [.openParenthesis, .closeParenthesis, .openBracket, .closeBracket,
                                         .openBrace, .closeBrace]
        return Keyword.allCases.map(\.rawValue) + Punctuator.allCases.filter { !brackets.contains($0) }.map(\.rawValue)
            + ["a", "item", "Item", "x1", "0", "42", "1.5", "5m", "\"text\"", "\"{a.b}\"", "\"\"\"\n  block\n  \"\"\"",
               "@sha256:" + String(repeating: "0f", count: 32), "\n", "\n", "\n", "\n", "// note\n", "/// doc\n"]
    }()

    /// The tokens of the valid files as pieces, brackets left out, each as often as the files hold it.
    private static let corpusPieces: [String] = validFiles.flatMap { bytes in
        Lexer.lex(SourceFile(path: "Any.nms", bytes: bytes)).tokens.compactMap { token -> String? in
            if case .punctuator(let punctuator) = token.kind, "()[]{}".contains(punctuator.rawValue) { return nil }
            return token.range.isEmpty ? nil : String(bytes: bytes[token.range], encoding: .utf8)
        }
    }

    /// Where a run of tokens is put: at the top of a file, or in a member list, a block of statements, a view's
    /// body, an expression, a type or a call's arguments.
    private static let contexts: [(before: String, after: String)] = [
        ("", ""),
        ("screen A() {\n  ", "\n}\n"),
        ("screen A() {\n  action go() {\n    ", "\n  }\n}\n"),
        ("screen A() {\n  body {\n    ", "\n  }\n}\n"),
        ("func f(a: integer) -> integer {\n  return ", "\n}\n"),
        ("type A {\n  items: ", " plain\n}\n"),
        ("func f(a: integer) -> integer {\n  return f(", ")\n}\n")
    ]

    /// A run of up to `count` pieces in one of the ``contexts``, a space after each piece, half of them from the
    /// valid files, with brackets that open and close in pairs, at most `depth` open at once; most runs close what
    /// they open.
    private static func tokenRun(count: Int, depth: Int, opening: Int, using random: inout SeededRandom) -> [UInt8] {
        let context = contexts.randomElement(using: &random) ?? ("", "")
        var text = context.before
        var open: [String] = []
        for _ in 0..<Int.random(in: 0...count, using: &random) {
            let roll = Int.random(in: 0..<100, using: &random)
            if roll < opening, open.count < depth {
                let pair = [("(", ")"), ("[", "]"), ("{", "}")].randomElement(using: &random) ?? ("(", ")")
                text += pair.0 + " "
                open.append(pair.1)
            } else if roll < opening + 10, let close = open.popLast() {
                text += close + " "
            } else {
                let source = Bool.random(using: &random) ? pieces : corpusPieces
                text += (source.randomElement(using: &random) ?? "a") + " "
            }
        }
        if Int.random(in: 0..<4, using: &random) > 0 {
            text += open.reversed().joined(separator: " ")
        }
        return Array((text + context.after).utf8)
    }

    /// Up to 64 bytes, each any value.
    private static func randomBytes(using random: inout SeededRandom) -> [UInt8] {
        (0..<Int.random(in: 0...64, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) }
    }

    /// The source files of the vectors (spec 12.1) and of the shop example, each with its bytes.
    private static let sourceFiles: [(path: String, bytes: [UInt8])] = {
        let folders = ["vectors", "examples/shop"].map { Specification.folder.appending(path: $0) }
        var files: [(path: String, bytes: [UInt8])] = []
        for folder in folders {
            let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
            while let url = walk?.nextObject() as? URL {
                guard url.pathExtension == "nms", let data = try? Data(contentsOf: url) else { continue }
                files.append((String(url.path.dropFirst(Specification.folder.path.count + 1)), Array(data)))
            }
        }
        return files.sorted { $0.path < $1.path }
    }()

    /// The source files that read with no error, which mutations start from.
    private static let validFiles: [[UInt8]] = sourceFiles.map(\.bytes).filter {
        Parser.parse(SourceFile(path: "Any.nms", bytes: $0)).errors.isEmpty
    }

    /// A valid file broken by one to three edits at its tokens: one taken out, written twice, swapped with the next,
    /// or replaced by a piece, or a piece put before it.
    private static func mutant(using random: inout SeededRandom) -> [UInt8] {
        var bytes = validFiles.randomElement(using: &random) ?? []
        for _ in 0..<Int.random(in: 1...3, using: &random) {
            let ranges = Lexer.lex(SourceFile(path: "Any.nms", bytes: bytes)).tokens.map(\.range).filter { !$0.isEmpty }
            guard let pick = ranges.indices.randomElement(using: &random) else { break }
            let range = ranges[pick]
            let piece = Array(((pieces.randomElement(using: &random) ?? "a") + " ").utf8)
            switch Int.random(in: 0..<5, using: &random) {
            case 0:
                bytes.removeSubrange(range)
            case 1:
                bytes.insert(contentsOf: bytes[range] + [UInt8(ascii: " ")], at: range.lowerBound)
            case 2:
                bytes.replaceSubrange(range, with: piece.dropLast())
            case 3:
                bytes.insert(contentsOf: piece, at: range.lowerBound)
            default:
                guard pick + 1 < ranges.count else { continue }
                let next = ranges[pick + 1]
                let swapped = Array(bytes[next]) + bytes[range.upperBound..<next.lowerBound] + bytes[range]
                bytes.replaceSubrange(range.lowerBound..<next.upperBound, with: swapped)
            }
        }
        return bytes
    }

    // MARK: - Any input

    @Test func randomBytesReadWhole() {
        checkProperty(cases: Self.cases, seed: 0x9A75_E701, generate: Self.randomBytes) { Self.violation($0) == nil }
    }

    @Test func runsOfTokensReadWhole() {
        checkProperty(cases: Self.cases, seed: 0x9A75_E702, generate: { random in
            Self.tokenRun(count: 60, depth: 8, opening: 10, using: &random)
        }, holds: { Self.violation($0) == nil })
    }

    @Test func runsOfTokensNestedToTheLimitReadWhole() {
        checkProperty(cases: 300, seed: 0x9A75_E703, generate: { random in
            Self.tokenRun(count: 400, depth: Int.random(in: 60...66, using: &random), opening: 40, using: &random)
        }, holds: { Self.violation($0) == nil })
    }

    @Test func validFilesBrokenBySmallEditsReadWhole() throws {
        try #require(Self.validFiles.count > 100)
        checkProperty(cases: 2_000, seed: 0x9A75_E704, generate: Self.mutant) { Self.violation($0) == nil }
    }

    // MARK: - The corpus

    @Test func everyVectorInputAndTheShopExampleReadsWholeAndPrintsBack() throws {
        try #require(Self.sourceFiles.count > 600)
        for file in Self.sourceFiles {
            #expect(Self.violation(file.bytes) == nil, "\(file.path)")
        }
    }

    // MARK: - Size and nesting

    /// A construct repeated with no bracket around each repeat, so that only the file's size bounds how deep the
    /// tree it makes is, or how long it runs.
    enum Chain: String, CaseIterable, Sendable {
        case conditionalsInTheirTrueBranch, conditionalsInTheirFalseBranch, coalescing, elseIfs, typeArguments
        case awaits, tries, prefixes, additions, members, calls, indexes, modifiers, commentedCoalescing

        /// The file, as many repeats as fit in the size limit.
        var file: [UInt8] {
            let function = "func f(a: integer?) -> integer {\n  return "
            let action = "screen A() {\n  action go() {\n    "
            let view = "screen A() {\n  body {\n    "
            let elseIf = " else if a {\n      go()\n    }"
            return switch self {
            case .conditionalsInTheirTrueBranch: Self.filled(function, "a ? ", "1", " : 2", "\n}\n")
            case .conditionalsInTheirFalseBranch: Self.filled(function, "a ? 1 : ", "2", "", "\n}\n")
            case .coalescing: Self.filled(function, "a ?? ", "1", "", "\n}\n")
            case .elseIfs: Self.filled(action + "if a {\n      go()\n    }", elseIf, "", "", "\n  }\n}\n")
            case .typeArguments: Self.filled("type A {\n  items: ", "list<", "integer", ">", " plain\n}\n")
            case .awaits: Self.filled(action + "let x = ", "await ", "f()", "", "\n  }\n}\n")
            case .tries: Self.filled(action + "let x = ", "try ", "f()", "", "\n  }\n}\n")
            case .prefixes: Self.filled(function, "!", "a", "", "\n}\n")
            case .additions: Self.filled(function, "a + ", "a", "", "\n}\n")
            case .members: Self.filled(function + "a", ".b", "", "", "\n}\n")
            case .calls: Self.filled(function + "f", "()", "", "", "\n}\n")
            case .indexes: Self.filled(function + "a", "[0]", "", "", "\n}\n")
            case .modifiers: Self.filled(view + "Text(\"a\")", "\n      .bold()", "", "", "\n  }\n}\n")
            case .commentedCoalescing: Self.filled(function + "f(", "a ?? // note\n", "1", "", ")\n}\n")
            }
        }

        /// A file of `prefix`, `unit` repeated as often as the size limit allows, `middle`, `closer` repeated as
        /// often, and `suffix`.
        private static func filled(_ prefix: String, _ unit: String, _ middle: String, _ closer: String,
                                   _ suffix: String) -> [UInt8] {
            let repeats = (Lexer.maximumFileBytes - (prefix + middle + suffix).utf8.count) / (unit + closer).utf8.count
            let text = prefix + String(repeating: unit, count: repeats) + middle
                + String(repeating: closer, count: repeats) + suffix
            return Array(text.utf8)
        }

        /// The code of the first error the file has, or nil when it reads clean.
        var firstError: DiagnosticCode? {
            switch self {
            case .awaits, .tries: .effectNotAlone
            case .prefixes: .doublePrefix
            case .commentedCoalescing: .misplacedComment
            default: nil
            }
        }
    }

    @Test(arguments: Chain.allCases)
    func aConstructRepeatedToTheSizeLimitReadsWhole(chain: Chain) {
        let file = chain.file
        #expect(file.count <= Lexer.maximumFileBytes && file.count > Lexer.maximumFileBytes - 64)
        let tree = Parser.parse(SourceFile(path: "Any.nms", bytes: file))
        #expect(Self.violation(tree) == nil)
        #expect(tree.firstError?.code == chain.firstError)
    }
}
