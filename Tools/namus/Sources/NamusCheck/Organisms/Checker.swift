import NamusSyntax

/// Checks a project's static semantics, as chapter 8 of the language says: the steps of 8.1 up to lowering.
///
/// Checking is total: any files give a result. The check reads and parses every source file, applies the value and
/// structure checks, binds every name to what it names and checks the rules of chapter 8. A project that passes
/// those steps is then held to the bounds of the IR that its source can break (8.12).
///
/// ```swift
/// let checked = Checker.check([ProjectFile(path: "Home.nms", text: "screen Home() {\n  Text(\"Hi\")\n}\n")],
///                             with: .conformance, for: .debug)
/// checked.firstError?.code   // N0201, missingManifest: the folder has no `app.nms`
/// ```
public enum Checker {
    /// Checks the project whose folder holds `files`, built for the host whose vocabulary is `vocabulary`, as a
    /// debug or a release `build` (7.3). The caller always says which: a release build refuses what a debug build
    /// only warns of.
    ///
    /// The check walks each file's tree as deep as its brackets nest, so it runs on a thread with a large stack, as
    /// the parser does for a file that nests deeply; the calling thread waits for it.
    public static func check(_ files: [ProjectFile], with vocabulary: Vocabulary, for build: Build) -> CheckedProject {
        LargeStack.run { checking(files, with: vocabulary, for: build) }
    }

    /// The steps of 8.1 up to lowering, on the calling thread.
    private static func checking(_ files: [ProjectFile], with vocabulary: Vocabulary, for build: Build)
        -> CheckedProject {
        var findings = Findings(build: build)
        let project = ProjectReading.read(files, into: &findings)
        ValueChecks.check(project, into: &findings)
        StructureChecks.check(project, into: &findings)
        LaterConstructs.check(project, into: &findings)
        CredentialCheck.check(project, into: &findings)
        DeclarationCounts.check(project, into: &findings)
        let scope = Declarations.collect(project, vocabulary: vocabulary, into: &findings)
        var declarations = DeclarationChecker(project, scope: scope, vocabulary: vocabulary, into: &findings)
        declarations.check(project, into: &findings)
        return CheckedProject(diagnostics: findings.counted, ofStep5: findings.countedOfStep5, sources: project.sources,
                              model: declarations.model)
    }
}
