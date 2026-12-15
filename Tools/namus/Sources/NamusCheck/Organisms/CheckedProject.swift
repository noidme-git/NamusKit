import NamusSyntax

/// A project, checked: what is wrong with it, in the order of spec 7.4, and what lowering reads.
public struct CheckedProject: Sendable {
    /// Every diagnostic the check reports, in the order of 7.4. A file with a lexical or syntax error reports that
    /// error alone (2.3).
    public let diagnostics: [Diagnostic]
    /// The tree of each source file, in the order of the project's paths.
    package let sources: [SyntaxTree]
    /// What the check found out about the sources' nodes: types, resolved names and marks. Lowering (chapter 9)
    /// reads it when the project has no error of steps 1 to 3, and never checks again.
    package let model: CheckedModel
    /// The diagnostics that step 5 of 8.1 found, the rules of the IR: none when steps 1 to 3 found an error.
    package let ofStep5: Set<Diagnostic>

    init(diagnostics: [Diagnostic], ofStep5: [Diagnostic], sources: [SyntaxTree], model: CheckedModel) {
        self.diagnostics = diagnostics.sorted { $0.precedes($1) }
        self.ofStep5 = Set(ofStep5)
        self.sources = sources
        self.model = model
    }

    /// The first diagnostic of a refused project (8.1, 2.3): the first error of the first file, in the order of
    /// 7.4, that has one. Nil when the project is accepted.
    public var firstError: Diagnostic? {
        diagnostics.first { $0.severity == .error }
    }
}
