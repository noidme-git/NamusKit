import NamusSyntax

/// A project, checked: what is wrong with it, in the order of spec 7.4.
public struct CheckedProject: Sendable {
    /// Every diagnostic the check reports, in the order of 7.4. A file with a lexical or syntax error reports that
    /// error alone (2.3).
    public let diagnostics: [Diagnostic]

    init(diagnostics: [Diagnostic]) {
        self.diagnostics = diagnostics.sorted { $0.precedes($1) }
    }

    /// The first diagnostic of a refused project (8.1, 2.3): the first error of the first file, in the order of
    /// 7.4, that has one. Nil when the project is accepted.
    public var firstError: Diagnostic? {
        diagnostics.first { $0.severity == .error }
    }
}
