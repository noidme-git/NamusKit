import NamusSyntax

/// The canonical format of a Namus source file (spec chapter 6): the one layout `namus fmt` prints.
///
/// A file gets its canonical form only when that form keeps it. The form is read back before it is given: it must fit
/// in a source file (4.13), read with no error, hold the same items in each list as the file (FP2), and be its own
/// canonical form (FP1). Otherwise the file is refused with N1054 and keeps its own layout.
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
        /// (2.3), or N1054 when its canonical form wouldn't keep it.
        case refused(Diagnostic)
    }

    /// The most brackets open at once that a file may have for its printing to run on the calling thread. The
    /// printer's depth grows with the nesting, so a file that nests deeper is printed on a thread with a large stack.
    static let nestingPrintedInPlace = 16

    /// The canonical form of `source`, or the error that keeps it from having one.
    public static func format(_ source: SourceFile) -> Outcome {
        let tree = Parser.parse(source)
        if let error = tree.firstError { return .refused(error) }
        let formatting: @Sendable () -> Outcome = { readBack(printing(tree), of: tree) }
        return deepestNesting(of: tree) <= nestingPrintedInPlace ? formatting() : LargeStack.run(formatting)
    }

    /// What `namus fmt --check` reports for `source`: the error that keeps it from having a canonical form, or N1050
    /// at the first line where the two differ; nil when the file is in its canonical form.
    public static func check(_ source: SourceFile) -> Diagnostic? {
        switch format(source) {
        case .refused(let error): error
        case .formatted(let canonical): firstDifference(between: source, and: canonical)
        }
    }

    // MARK: - Printing and reading back

    /// A tree printed in the canonical format: its bytes and the items of its lists, or the first comment that no
    /// rule places.
    private enum Printing {
        case printed([UInt8], ItemCensus)
        case misplaced(Comment)
    }

    /// The file `tree` reads, printed.
    private static func printing(_ tree: SyntaxTree) -> Printing {
        let printer = Printer(tree)
        do throws(Printer.Misplaced) {
            let lines = try printer.file()
            let bytes = Array((lines.map(\.printed).joined(separator: "\n") + "\n").utf8)
            return .printed(bytes, ItemCensus(tree: printer.tree, lists: printer.lists))
        } catch {
            return .misplaced(error.comment)
        }
    }

    /// `printed`, the canonical form of `tree`, given only when it keeps the file: when it fits in a source file
    /// (4.13), reads with no error, holds the same items in each list (FP2) and is its own canonical form (FP1).
    private static func readBack(_ printed: Printing, of tree: SyntaxTree) -> Outcome {
        let source = tree.source
        switch printed {
        case .misplaced(let comment):
            return .refused(Diagnostic(
                .misplacedComment, file: source.path, at: .span(source.span(comment.range)), rule: "6.8",
                found: String(decoding: source.bytes[comment.range], as: UTF8.self),
                message: "A comment where the formatter can't keep it. Move it to its own line above the item."))
        case .printed(let canonical, let items):
            guard canonical.count <= Lexer.maximumFileBytes else {
                return .refused(Diagnostic(
                    .notFormattable, file: source.path, at: nil, rule: "4.13",
                    message: "In the canonical format the file would be \(grouped(canonical.count)) bytes, over the "
                        + "\(grouped(Lexer.maximumFileBytes)) a source file may hold, so it couldn't be read. Split "
                        + "it into smaller files. The file is left as it is."))
            }
            let reread = Parser.parse(SourceFile(path: source.path, bytes: canonical))
            guard reread.firstError == nil, case .printed(let again, let rereadItems) = printing(reread) else {
                return .refused(readsDifferently(at: nil, in: tree))
            }
            if let difference = items.difference(from: rereadItems) {
                return .refused(readsDifferently(at: difference.tokens, in: tree))
            }
            return again == canonical ? .formatted(canonical) : .refused(readsDifferently(at: nil, in: tree))
        }
    }

    /// N1054 for a file whose canonical form would read as another file: spanning the first and last tokens of the
    /// list whose items would change, or the whole file when `tokens` is nil.
    private static func readsDifferently(at tokens: ClosedRange<Int>?, in tree: SyntaxTree) -> Diagnostic {
        let source = tree.source
        guard let tokens else {
            return Diagnostic(
                .notFormattable, file: source.path, at: nil, rule: "6.1",
                message: "Printed in the canonical format, the file would read differently, so it is left as it is.")
        }
        let all = tree.lexed.tokens
        let span = source.span(all[tokens.lowerBound].range.lowerBound..<all[tokens.upperBound].range.upperBound)
        return Diagnostic(
            .notFormattable, file: source.path, at: .span(span), rule: "6.1",
            message: "Printed in the canonical format, the items here would read differently, so the file would "
                + "change. A line that ends with an operator takes the line after it as more of its operands: "
                + "complete that line. The file is left as it is.")
    }

    /// `number` in digits, in groups of three joined by `,`: `78,035`.
    private static func grouped(_ number: Int) -> String {
        let digits = Array(String(number))
        var text = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { text += "," }
            text.append(digit)
        }
        return text
    }

    // MARK: - Check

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
