import NamusSyntax

/// The canonical format of a Namus source file (spec chapter 6): the one layout `namus fmt` prints.
///
/// ```swift
/// let source = SourceFile(path: "Home.nms", text: "screen Home(){\n body{ Text(\"Home\") }\n}\n")
/// CanonicalFormat.format(source)   // .formatted: "screen Home() {\n  body {\n    Text(\"Home\")\n  }\n}\n"
/// CanonicalFormat.check(source)?.code   // N1050, notFormatted, at line 1
/// ```
public enum CanonicalFormat {
    /// What formatting a file gives.
    public enum Outcome: Sendable, Equatable {
        /// The file's canonical form.
        case formatted([UInt8])
        /// Why the file has none: its first lexical or syntax error, since the formatter prints no file that has one
        /// (2.3).
        case refused(Diagnostic)
    }

    /// The most brackets open at once that a file may have for its printing to run on the calling thread. The
    /// printer's depth grows with the nesting, so a file that nests deeper is printed on a thread with a large stack.
    static let nestingPrintedInPlace = 16

    /// The canonical form of `source`, or the error that keeps it from having one.
    public static func format(_ source: SourceFile) -> Outcome {
        let tree = Parser.parse(source)
        if let error = tree.firstError { return .refused(error) }
        let printing: @Sendable () -> Outcome = { printed(tree) }
        return deepestNesting(of: tree) <= nestingPrintedInPlace ? printing() : LargeStack.run(printing)
    }

    /// What `namus fmt --check` reports for `source`: the error that keeps it from having a canonical form, or N1050
    /// at the first line where the two differ; nil when the file is in its canonical form.
    public static func check(_ source: SourceFile) -> Diagnostic? {
        switch format(source) {
        case .refused(let error): error
        case .formatted(let canonical): firstDifference(between: source, and: canonical)
        }
    }

    /// The file `tree` reads, printed.
    private static func printed(_ tree: SyntaxTree) -> Outcome {
        do throws(Printer.Misplaced) {
            let lines = try Printer(tree).file()
            return .formatted(Array((lines.map(\.printed).joined(separator: "\n") + "\n").utf8))
        } catch {
            let range = error.comment.range
            return .refused(Diagnostic(
                .misplacedComment, file: tree.source.path, at: .span(tree.source.span(range)), rule: "6.8",
                found: String(decoding: tree.source.bytes[range], as: UTF8.self),
                message: "A comment where the formatter can't keep it. Move it to its own line above the item."))
        }
    }

    /// N1050 at the first line of `source` that differs from that line of `canonical`, terminator included, with
    /// the line's text as its span; nil when the two are equal. Lines before the first byte that differs are equal,
    /// so that byte's line is the first that differs; when `source` ends there, the span is empty.
    private static func firstDifference(between source: SourceFile, and canonical: [UInt8]) -> Diagnostic? {
        let bytes = source.bytes
        let common = zip(bytes, canonical).prefix { $0 == $1 }.count
        guard common < max(bytes.count, canonical.count) else { return nil }
        let lineFeed = UInt8(ascii: "\n")
        let start = bytes[..<common].lastIndex(of: lineFeed).map { $0 + 1 } ?? 0
        var end = bytes[start...].firstIndex(of: lineFeed) ?? bytes.count
        if end > start, bytes[end - 1] == UInt8(ascii: "\r") { end -= 1 }
        return Diagnostic(
            .notFormatted, file: source.path, at: .span(source.span(start..<end)), rule: "6.1",
            message: "The file is not in the canonical format. Run `namus fmt`.")
    }

    /// The most brackets open at once in `tree`'s tokens.
    private static func deepestNesting(of tree: SyntaxTree) -> Int {
        var depth = 0
        var deepest = 0
        for token in tree.lexed.tokens {
            guard case .punctuator(let punctuator) = token.kind else { continue }
            switch punctuator {
            case .openParenthesis, .openBracket, .openBrace: depth += 1
            case .closeParenthesis, .closeBracket, .closeBrace: depth -= 1
            default: break
            }
            deepest = max(deepest, depth)
        }
        return deepest
    }
}
