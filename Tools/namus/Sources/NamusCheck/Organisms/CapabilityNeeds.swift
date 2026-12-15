import NamusSyntax

/// The names of the manifest's `needs` (spec 8.8.1, 8.12; 0.1 §8), found at step 5 once every body is checked: a
/// name the language keeps is N0319; one nothing registers is N0502, with the capabilities there are; and one that
/// no call of the project uses is the warning N0503; each at the name.
enum CapabilityNeeds {
    /// Reports what is wrong with the names of `app`'s `needs`, given the capabilities the project's calls use and
    /// those `vocabulary` registers.
    static func check(_ app: Declared?, used: Set<String>, vocabulary: Vocabulary, into findings: inout Findings) {
        guard let app else { return }
        let tree = app.tree
        let registered = vocabulary.capabilities.map(\.name)
        let clauses = app.node.node(.memberBlock)?.nodes.filter { MemberTable.kind(of: $0, in: tree) == .needs } ?? []
        for name in clauses.flatMap(\.nodes) where name.kind == .qualifiedName {
            let written = name.qualifiedName(in: tree)
            let located = Located(file: tree.source.path, span: name.span, name: written)
            if Capabilities.isReserved(written) {
                findings.report(located.diagnostic(.reservedName, "`\(written)` is one of the language's own actions "
                                                   + "or in one of their areas, where no capability is registered. "
                                                   + "Remove it."), at: .intermediateRepresentation)
            } else if !Capabilities.builtIn.contains(written), !registered.contains(written) {
                let candidates = Candidates(for: written, among: registered + Capabilities.builtIn)
                findings.report(located.diagnostic(.capabilityNotRegistered, candidates: candidates.names, "Nothing "
                                                   + "registers `\(written)`, so the app can't use it. Register it "
                                                   + "in the app's Swift, or remove it. " + (candidates.ending ?? "")),
                                at: .intermediateRepresentation)
            }
            if !used.contains(written) {
                findings.report(located.diagnostic(.capabilityUnused, severity: .warning, "Nothing uses "
                                                   + "`\(written)`. Remove it, so the app needs only what it does."),
                                at: .intermediateRepresentation)
            }
        }
    }

    /// A name of `needs`: its file, its span and its text.
    private struct Located {
        /// The manifest's path.
        let file: String
        /// The name's span.
        let span: SourceSpan
        /// The name, its parts joined by `.`.
        let name: String

        /// A diagnostic of `code` at the name.
        func diagnostic(
            _ code: DiagnosticCode, severity: Diagnostic.Severity = .error, candidates: [String] = [],
            _ message: String
        ) -> Diagnostic {
            Diagnostic(code, severity, file: file, at: .span(span), rule: "0.1 §8", found: name,
                       candidates: candidates, message: message)
        }
    }
}
