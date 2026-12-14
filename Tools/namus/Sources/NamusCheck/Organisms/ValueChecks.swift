import NamusSyntax

/// The value checks of 4.1 that the lexer leaves to the compiler: the text rule of 4.11.6 (N1006), which belongs
/// to the 0.1 format's kit. The lexer applies the others (N1004, N1008, N1021) as it reads each token.
enum ValueChecks {
    /// Applies the text rule to every string literal and block string literal of `project`'s readable files.
    static func check(_ project: ReadProject, into findings: inout Findings) {
        for tree in project.sources where tree.firstError == nil {
            for token in tree.lexed.tokens where token.kind == .stringLiteral || token.kind == .blockStringLiteral {
                guard let value = tree.value(ofString: token), !TextRule.isMet(by: value) else { continue }
                findings.report(Diagnostic(
                    .textRule, file: tree.source.path, at: .span(tree.span(token)), rule: "4.11.6",
                    found: tree.text(token),
                    message: "The string's value breaks the text rule: no control character but a tab or a line "
                        + "end, no bidi control, no invisible character where none is drawn, and at most "
                        + "4,096 characters."
                ))
            }
        }
    }
}
