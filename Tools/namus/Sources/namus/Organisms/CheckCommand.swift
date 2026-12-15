import NamusSyntax

/// `namus check`: reads every source file under the paths it is given (``SourceFiles``), and reports their
/// diagnostics.
///
/// A path that names nothing, a file given by a path that doesn't end in `.nms`, or a file the command can't read,
/// stops the run before anything is reported.
struct CheckCommand {
    /// Where the files are read from.
    let fileSystem: any FileSystem

    /// Reads the files under `paths` and reports their diagnostics: as text (spec 7.9), or as JSON (7.10). The status
    /// is 1 when any diagnostic is an error, and 2 when a path can't be read.
    func run(paths: [String], json: Bool) -> CommandResult {
        let files = SourceFiles(fileSystem: fileSystem)
        var diagnostics: [Diagnostic] = []
        do throws(SourceFiles.Refusal) {
            for source in try files.sources(at: paths) {
                let file = SourceFile(path: source.reported, bytes: try files.bytes(of: source))
                diagnostics += Parser.parse(file).diagnostics
            }
        } catch {
            return .refused(error.message)
        }
        return .reporting(diagnostics, json: json)
    }
}
