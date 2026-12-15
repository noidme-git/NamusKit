import NamusSyntax

/// The rule of bundled content (spec 8.8.5): a source that reads a `bundled` endpoint reads the project's file
/// `data/<name>.json`, which lowering copies into the bundle (9.1). A project without the file is N0303 at the string
/// literal, found at step 5. An endpoint no source reads isn't lowered, so its file isn't looked for.
enum BundledContent {
    /// Reports each of `reads` whose file `project` doesn't hold, once, in the order of the literals.
    static func check(
        _ reads: Set<EndpointSignature.Bundled>, in project: ReadProject, into findings: inout Findings
    ) {
        let held = Set(project.resources.map(\.path))
        for bundled in reads.sorted(by: { ($0.file, $0.span.start) < ($1.file, $1.span.start) })
        where !held.contains("data/\(bundled.name).json") {
            findings.report(Diagnostic(.unknownSource, file: bundled.file, at: .span(bundled.span), rule: "8.8.5",
                                       found: bundled.name, message: "The project has no file `data/"
                                           + "\(bundled.name).json`, which a source reads. Add it, or name another."),
                            at: .intermediateRepresentation)
        }
    }
}
