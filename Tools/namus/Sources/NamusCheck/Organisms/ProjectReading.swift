import NamusSyntax

/// A project's folder, read (spec 8.1, step 1): its source files parsed, and its resource files.
struct ReadProject: Sendable {
    /// The source files, parsed, in code point order of their paths (7.4). The manifest is among them.
    let sources: [SyntaxTree]
    /// The resource files, in code point order of their paths.
    let resources: [ProjectFile]

    /// The manifest, when the folder has `app.nms` at its top.
    var manifest: SyntaxTree? { sources.first { $0.source.path == Self.manifestPath } }

    /// The path of the manifest (8.3).
    static let manifestPath = "app.nms"
}

/// Reads a project's folder (spec 8.3): which files it holds, and each source file parsed. Reports a folder with
/// no manifest, every file a project never holds, and what reading each source file finds.
enum ProjectReading {
    /// Reads `files` and reports what is wrong with them into `findings`.
    static func read(_ files: [ProjectFile], into findings: inout Findings) -> ReadProject {
        let files = files.sorted { Diagnostic.precedesInCodePointOrder($0.path, $1.path) }
        let manifest = files.first { $0.path == ReadProject.manifestPath }.map(parse)
        let layout = ProjectLayout(manifest: manifest)
        var sources: [SyntaxTree] = []
        var resources: [ProjectFile] = []
        for file in files {
            switch layout.role(of: file.path) {
            case .manifest: manifest.map { sources.append($0) }
            case .source: sources.append(parse(file))
            case .resource: resources.append(file)
            case .unexpected: findings.report(unexpected(file.path))
            case .hidden: break
            }
        }
        if manifest == nil {
            findings.report(Diagnostic(
                .missingManifest, file: ReadProject.manifestPath, at: nil, rule: "8.3",
                message: "The project has no manifest. Add `app.nms` at the top of its folder, with the app's "
                    + "declaration."
            ))
        }
        for tree in sources { findings.reportReading(of: tree) }
        return ReadProject(sources: sources, resources: resources)
    }

    private static func parse(_ file: ProjectFile) -> SyntaxTree {
        Parser.parse(SourceFile(path: file.path, bytes: file.bytes))
    }

    /// N0202 about the file at `path`, which is never read.
    private static func unexpected(_ path: String) -> Diagnostic {
        let parts = path.split(separator: "/")
        let message = if path.hasSuffix(".nms"), let top = parts.first,
                         ProjectLayout.resourceFolders.contains(String(top)) {
            "A source file can't be in `\(top)`, which holds resource files: move it to another folder."
        } else if path.hasSuffix("/app.nms") {
            "Only the `app.nms` at the top of the project is its manifest: remove this one, or rename it."
        } else {
            "A project holds source files (`.nms`) and the resource files of the 0.1 format, and this is "
                + "neither: remove it, or move it out of the project's folder."
        }
        return Diagnostic(.unexpectedFile, file: path, at: nil, rule: "8.3", message: message)
    }
}
