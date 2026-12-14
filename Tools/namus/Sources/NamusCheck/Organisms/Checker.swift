import NamusSyntax

/// Checks a project's static semantics, as chapter 8 of the language says: the steps of 8.1 up to lowering.
///
/// Checking is total: any files give a result. The check reads and parses every source file, applies the value and
/// structure checks, binds every name to what it names and checks the rules of chapter 8. A project that passes
/// those steps is then held to the bounds of the IR that its source can break (8.12).
///
/// ```swift
/// let checked = Checker.check([ProjectFile(path: "Home.nms", text: "screen Home() {\n  body {}\n}\n")],
///                             with: .conformance)
/// checked.firstError?.code   // N0201, missingManifest: the folder has no `app.nms`
/// ```
public enum Checker {
    /// Checks the project whose folder holds `files`, built for the host whose vocabulary is `vocabulary`.
    public static func check(_ files: [ProjectFile], with vocabulary: Vocabulary) -> CheckedProject {
        var findings = Findings()
        let project = ProjectReading.read(files, into: &findings)
        ValueChecks.check(project, into: &findings)
        StructureChecks.check(project, into: &findings)
        LaterConstructs.check(project, into: &findings)
        let scope = Declarations.collect(project, vocabulary: vocabulary, into: &findings)
        var declarations = DeclarationChecker(scope: scope, vocabulary: vocabulary)
        declarations.check(project, into: &findings)
        return CheckedProject(diagnostics: findings.counted)
    }
}
