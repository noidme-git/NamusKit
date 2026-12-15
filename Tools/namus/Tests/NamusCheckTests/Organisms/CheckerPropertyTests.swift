import Foundation
import NamusTestSupport
import Testing
@testable import NamusCheck
@testable import NamusSyntax

/// Properties of checking any project: the check always ends, within a fixed budget of cases and time, on runs of
/// tokens put where a project's files take them, on the projects of the check vectors broken by small edits, and on
/// chains as long as a file may hold. Its diagnostics are the same on every run, each reported once, each in a file
/// of the project with a span inside that file; a file with a reading error reports that error alone (2.3); an
/// error of step 5 never stands beside an error of steps 1 to 3 (8.1); and step 5 reports only codes of the IR.
///
/// The limit only ends a check that never would. The number of cases keeps each test near a tenth of it on the
/// shared machine, where the longest took about 14 seconds beside the other suites, so load alone never fails one.
@Suite(.timeLimit(.minutes(2)))
struct CheckerPropertyTests {
    // MARK: - The properties

    /// What is wrong with the check of `files`, or nil when every property holds.
    static func violation(_ files: [ProjectFile]) -> String? {
        let checked = Checker.check(files, with: .conformance, for: .debug)
        guard checked.diagnostics == Checker.check(files, with: .conformance, for: .debug).diagnostics else {
            return "two checks of one project differ"
        }
        let paths = Set(files.map(\.path))
        let trees = Dictionary(checked.sources.map { ($0.source.path, $0) }, uniquingKeysWith: { first, _ in first })
        var reported: Set<Diagnostic> = []
        for diagnostic in checked.diagnostics {
            let name = "\(diagnostic.code) in \(diagnostic.file)"
            guard reported.insert(diagnostic).inserted else { return "\(name) is reported twice" }
            guard paths.contains(diagnostic.file) || diagnostic.location == nil else {
                return "\(name) is about a file the project doesn't hold"
            }
            guard case .span(let span)? = diagnostic.location else { continue }
            guard let tree = trees[diagnostic.file] else { return "\(name) has a span in no source file" }
            guard span.start <= span.end, span.end <= tree.source.bytes.count, tree.source.span(span.range) == span
            else { return "\(name) has the span \(span)" }
            if let first = tree.firstError, diagnostic != first {
                return "\(name) stands beside its file's reading error"
            }
        }
        let errors = checked.diagnostics.filter { $0.severity == .error }
        if !checked.ofStep5.isEmpty, errors.contains(where: { !checked.ofStep5.contains($0) }) {
            return "an error of step 5 stands beside one of steps 1 to 3: \(errors.map(\.code.description).sorted())"
        }
        if let other = checked.ofStep5.first(where: { $0.code.number >= 900 }) {
            return "\(other.code), a code of the source, is reported at step 5, whose rules are the IR's (8.12)"
        }
        return nil
    }

    /// A file of a generated project, shown by its path and the start of its text when a property fails for it.
    struct GeneratedFile: CustomStringConvertible {
        /// The file.
        let file: ProjectFile

        var description: String {
            // A generated file may not be UTF-8, or be cut inside a character: decoding repairs what a failable
            // initializer would refuse, so the start of the file is still shown.
            // swiftlint:disable:next optional_data_string_conversion
            "\n\(file.path): \(String(decoding: file.bytes.prefix(400), as: UTF8.self))"
        }
    }

    /// Checks that every property holds for `cases` projects that `generate` makes from `seed`; records the first
    /// project one fails for, with fewer files when fewer still fail, with the seed and what fails.
    private func checkProjects(
        cases: Int, seed: UInt64, generate: (inout SeededRandom) -> [ProjectFile],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        checkProperty(cases: cases, seed: seed, generate: { generate(&$0).map(GeneratedFile.init) },
                      violation: { Self.violation($0.map(\.file)) }, sourceLocation: sourceLocation)
    }

    // MARK: - Inputs

    /// The corpus project (12.2), which a generated file joins.
    private static let corpus: [String: [UInt8]] = CheckVectors.corpus

    /// The corpus project with `files` added or put in their place.
    private static func project(_ files: [String: String]) -> [ProjectFile] {
        corpus.merging(files.mapValues { Array($0.utf8) }) { $1 }.map { ProjectFile(path: $0.key, bytes: $0.value) }
    }

    /// The paths of the source files that read with no error in each check vector's project, for the vectors that
    /// have one, so a mutant picks a vector first: one of many files weighs no more than one of few.
    private static let validSources: [(vector: Int, paths: [String])] = CheckVectors.compiler.indices.compactMap {
        let paths = CheckVectors.compiler[$0].files.filter { file in
            file.path.hasSuffix(".nms") && Parser.parse(SourceFile(path: file.path, bytes: file.bytes)).errors.isEmpty
        }.map(\.path)
        return paths.isEmpty ? nil : ($0, paths.sorted())
    }

    /// Pieces of a token run: every keyword, every punctuator but the brackets, the names the corpus, the roots and
    /// the vocabulary give, literals, line ends and comments.
    private static let pieces: [String] = {
        let brackets: Set<Punctuator> = [.openParenthesis, .closeParenthesis, .openBracket, .closeBracket,
                                         .openBrace, .closeBrace]
        return Keyword.allCases.map(\.rawValue) + Punctuator.allCases.filter { !brackets.contains($0) }.map(\.rawValue)
            + ["count", "items", "name", "app", "env", "settings", "navigate", "push", "data", "reload", "Home",
               "Text", "Button", "verbatim", "tap", "integer", "string", "list", "loadable", "Tone", "Item", "api",
               ".loading", ".primary", "0", "42", "1.5", "5m", "\"text\"", "\"{count}\"", "\n", "\n", "// note\n"]
    }()

    /// Where a run of tokens is put: the file, and the text before and after the run.
    private struct Context {
        let path: String
        let before: String
        let after: String

        init(_ path: String, _ before: String, _ after: String) {
            self.path = path
            self.before = before
            self.after = after
        }
    }

    /// The end of a screen whose root view is one view.
    private static let body = "\n\n  Text(verbatim(\"Run\"))\n}\n"

    /// Where a run of tokens is put: a screen's members (its root view among them), a view call's block, a `bottom`
    /// block, an action's block, a state's value, a parameter's type, an endpoint's parameters, the manifest's
    /// members, or a file of its own.
    private static let contexts: [Context] = [
        Context("Run.nms", "screen Run(items: list<integer> plain, name: string? plain) {\n  ", "\n}\n"),
        Context("Run.nms", "screen Run(items: list<integer> plain) {\n  state count: integer plain = 0\n\n"
                + "  VStack {\n    ", "\n  }\n}\n"),
        Context("Run.nms", "screen Run(items: list<integer> plain) {\n  state count: integer plain = 0\n\n"
                + "  Text(verbatim(\"Run\"))\n\n  bottom {\n    ", "\n  }\n}\n"),
        Context("Run.nms", "screen Run() {\n  state count: integer plain = 0\n\n  action go() {\n    ", "\n  }" + body),
        Context("Run.nms", "screen Run() {\n  state count: integer plain = ", body),
        Context("Run.nms", "screen Run(value: ", " plain) {" + body.dropFirst()),
        Context("run.nms", "endpoint e(", ") -> integer plain {\n  backend: .api\n  method: .get\n  path: \"e\"\n}\n"),
        Context("app.nms", "app Corpus {\n  edition: 1\n  root: Home()\n  ", "\n}\n"),
        Context("Run.nms", "", "")
    ]

    /// A project of the corpus and a run of up to `count` pieces in one of the ``contexts``, a space after each
    /// piece, with brackets that open and close in pairs, at most `depth` open at once; most runs close what they
    /// open.
    private static func tokenRun(count: Int, depth: Int, using random: inout SeededRandom) -> [ProjectFile] {
        let context = contexts.randomElement(using: &random) ?? contexts[0]
        var text = context.before
        var open: [String] = []
        for _ in 0..<Int.random(in: 0...count, using: &random) {
            let roll = Int.random(in: 0..<100, using: &random)
            if roll < 10, open.count < depth {
                let pair = [("(", ")"), ("[", "]"), ("{", "}")].randomElement(using: &random) ?? ("(", ")")
                text += pair.0 + " "
                open.append(pair.1)
            } else if roll < 20, let close = open.popLast() {
                text += close + " "
            } else {
                text += (pieces.randomElement(using: &random) ?? "count") + " "
            }
        }
        if Int.random(in: 0..<4, using: &random) > 0 {
            text += open.reversed().joined(separator: " ")
        }
        return project([context.path: text + context.after])
    }

    /// A check vector's project with one of its source files broken by one to three edits at its tokens: one taken
    /// out, written twice, swapped with the next, or replaced by a piece, or a piece put before it.
    private static func mutant(using random: inout SeededRandom) -> [ProjectFile] {
        guard let source = validSources.randomElement(using: &random),
              let path = source.paths.randomElement(using: &random) else { return [] }
        var files = CheckVectors.compiler[source.vector].files
        guard let index = files.firstIndex(where: { $0.path == path }) else { return files }
        var bytes = files[index].bytes
        for _ in 0..<Int.random(in: 1...3, using: &random) {
            let ranges = Lexer.lex(SourceFile(path: path, bytes: bytes)).tokens.map(\.range)
                .filter { !$0.isEmpty }
            guard let pick = ranges.indices.randomElement(using: &random) else { break }
            let range = ranges[pick]
            let piece = Array(((pieces.randomElement(using: &random) ?? "count") + " ").utf8)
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
        files[index] = ProjectFile(path: path, bytes: bytes)
        return files
    }

    // MARK: - Any input

    @Test func runsOfTokensCheckWithinTheBudget() {
        checkProjects(cases: 1_000, seed: 0xC4EC_0001) { random in
            Self.tokenRun(count: 60, depth: 8, using: &random)
        }
    }

    @Test func runsOfTokensNestedToTheLimitCheckWithinTheBudget() {
        checkProjects(cases: 200, seed: 0xC4EC_0002) { random in
            Self.tokenRun(count: 400, depth: Int.random(in: 60...66, using: &random), using: &random)
        }
    }

    @Test func checkVectorProjectsBrokenBySmallEditsCheckWithinTheBudget() throws {
        try #require(Self.validSources.count > 150)
        checkProjects(cases: 500, seed: 0xC4EC_0003, generate: Self.mutant)
    }

    @Test func everyCheckVectorProjectHoldsTheProperties() throws {
        try #require(CheckVectors.compiler.count > 200)
        for vector in CheckVectors.compiler {
            #expect(Self.violation(vector.files) == nil, "\(vector.id)")
        }
    }

    // MARK: - Size and nesting

    /// A construct repeated with no bracket around each repeat, so that only the file's size bounds how deep the
    /// tree it makes is: the check must still end, and hold the properties.
    enum Chain: String, CaseIterable, Sendable {
        case additions, conjunctions, coalescing, conditionalsInTheirTrueBranch, conditionalsInTheirFalseBranch
        case members, calls, indexes, typeArguments, elseIfs

        /// The project: the corpus, and a screen that holds as many repeats as fit in the size limit.
        var files: [ProjectFile] {
            let head = "screen Deep(items: list<integer> plain, name: string? plain) {\n"
                + "  state count: integer plain = 0\n\n  if "
            let tail = " {\n    Text(verbatim(\"Deep\"))\n  }\n}\n"
            let text = switch self {
            case .additions: Self.filled(head + "count", " + 1", "", "", " > 0" + tail)
            case .conjunctions: Self.filled(head, "count > 0 && ", "true", "", tail)
            case .coalescing: Self.filled(head + "(", "name ?? ", "\"none\"", "", ") == \"a\"" + tail)
            case .conditionalsInTheirTrueBranch: Self.filled(head, "count > 0 ? ", "true", " : false", tail)
            case .conditionalsInTheirFalseBranch: Self.filled(head, "count > 0 ? true : ", "false", "", tail)
            case .members: Self.filled(head + "name", ".count", "", "", " > 0" + tail)
            case .calls: Self.filled(head + "count", "()", "", "", tail)
            case .indexes: Self.filled(head + "items", "[0]", "", "", " > 0" + tail)
            case .typeArguments:
                Self.filled("screen Deep(cells: ", "list<", "integer", ">", " plain) {\n  Text(verbatim("
                            + "\"Deep\"))\n}\n")
            case .elseIfs:
                Self.filled(head + "count > 0 {\n      Text(verbatim(\"A\"))\n    }", " else if count > 1 {\n"
                            + "      Text(verbatim(\"B\"))\n    }", "", "", "\n  }\n}\n")
            }
            return CheckerPropertyTests.project(["Deep.nms": text])
        }

        /// `head`, then `open` repeated, `middle`, `close` repeated as often, and `tail`: as many repeats as fit in
        /// a source file.
        private static func filled(
            _ head: String, _ open: String, _ middle: String, _ close: String, _ tail: String
        ) -> String {
            let fixed = head.utf8.count + middle.utf8.count + tail.utf8.count
            let count = (Lexer.maximumFileBytes - fixed) / (open.utf8.count + close.utf8.count)
            return head + String(repeating: open, count: count) + middle + String(repeating: close, count: count)
                + tail
        }
    }

    @Test(arguments: Chain.allCases)
    func aChainAsLongAsAFileMayHoldChecksWithinTheBudget(_ chain: Chain) {
        let files = chain.files
        #expect(files.first { $0.path == "Deep.nms" }.map(\.bytes.count) ?? 0 <= Lexer.maximumFileBytes)
        #expect(Self.violation(files) == nil)
    }
}
