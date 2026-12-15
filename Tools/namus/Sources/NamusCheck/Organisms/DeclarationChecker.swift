import NamusSyntax

/// Checks each declaration of a project (steps 2 and 3 of 8.1): first the signatures every body reads, then each
/// body, file by file, binding every name (8.4) and typing every expression (8.5). A file with a reading error is
/// read for its names, but not checked: it reports that error alone (2.3).
struct DeclarationChecker {
    /// What every body reads.
    let context: CheckContext
    /// What the check found out, for lowering.
    private(set) var model: CheckedModel

    /// Reads the signatures of `project`'s declarations.
    init(
        _ project: ReadProject, scope: ProjectScope, vocabulary: Vocabulary, into findings: inout Findings
    ) {
        var model = CheckedModel()
        let types = TypeResolver(scope: scope, vocabulary: vocabulary)
        let signatures = SignatureReading(scope: scope, vocabulary: vocabulary, types: types)
            .read(project, into: &findings, model: &model)
        context = CheckContext(scope: scope, vocabulary: vocabulary, types: types, signatures: signatures)
        self.model = model
    }

    /// Checks the body of every declaration of `project`'s readable files, then the names of the manifest's
    /// `needs` against the capabilities the bodies use, what sensitive decisions decide through the components
    /// they draw (8.6), the words given to parameters that reach a text place (8.7.1), and the files of the
    /// bundled content that sources read (8.8.5).
    mutating func check(_ project: ReadProject, into findings: inout Findings) {
        var used: Set<String> = []
        var components = ComponentDecisions()
        var textReach = TextReach()
        var bundled: Set<EndpointSignature.Bundled> = []
        for tree in project.sources where tree.firstError == nil {
            var checker = FileChecker(context: context, tree: tree, findings: findings, model: model)
            checker.checkFile()
            findings = checker.findings
            model = checker.model
            used.formUnion(checker.usedCapabilities)
            components.formUnion(checker.components)
            textReach.formUnion(checker.textReach)
            bundled.formUnion(checker.bundledReads)
        }
        CapabilityNeeds.check(context.scope.app, used: used, vocabulary: context.vocabulary, into: &findings)
        components.report(into: &findings)
        textReach.report(into: &findings)
        BundledContent.check(bundled, in: project, into: &findings)
    }
}

/// What the check of every body reads: the project's declarations, the vocabulary and the signatures.
struct CheckContext: Sendable {
    /// The project's declarations.
    let scope: ProjectScope
    /// The host's vocabulary.
    let vocabulary: Vocabulary
    /// What written types name.
    let types: TypeResolver
    /// The signatures of the declarations.
    let signatures: Signatures
}
