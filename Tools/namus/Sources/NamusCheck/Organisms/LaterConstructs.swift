import NamusSyntax

/// The constructs a later revision gives a meaning (spec chapter 10): each is N1901, an error of step 3, and this
/// revision gives it no meaning of its own. One function per row of 10.2.
enum LaterConstructs {
    /// Reports every construct of 10.2 in `project`'s readable files.
    static func check(_ project: ReadProject, into findings: inout Findings) {
        for tree in project.sources where tree.firstError == nil {
            imports(in: tree, into: &findings)
            stringsWithLineEnds(in: tree, into: &findings)
        }
    }

    /// D1: `import`, at the word.
    private static func imports(in tree: SyntaxTree, into findings: inout Findings) {
        for node in tree.root.imports {
            guard let word = node.tokens.first else { continue }
            findings.report(later(tree, tree.span(word), "`import`", milestone: "M4"))
        }
    }

    /// D40: a string literal whose value holds a tab, a line feed or a carriage return, at the literal.
    private static func stringsWithLineEnds(in tree: SyntaxTree, into findings: inout Findings) {
        for token in tree.lexed.tokens where token.kind == .stringLiteral || token.kind == .blockStringLiteral {
            let holdsOne = tree.value(ofString: token)?.parts.contains { part in
                guard case .text(let text) = part else { return false }
                return text.unicodeScalars.contains { $0 == "\t" || $0 == "\n" || $0 == "\r" }
            }
            guard holdsOne == true else { continue }
            findings.report(later(tree, tree.span(token), "a string whose value holds a tab or a line end",
                                  milestone: "M3"))
        }
    }

    private static func later(_ tree: SyntaxTree, _ span: SourceSpan, _ construct: String, milestone: String)
        -> Diagnostic {
        Diagnostic(
            .notYetSupported, file: tree.source.path, at: .span(span), rule: "10.2",
            message: "A later revision of the language defines \(construct) (\(milestone)). Write it with the "
                + "constructs of chapter 8 meanwhile."
        )
    }
}
