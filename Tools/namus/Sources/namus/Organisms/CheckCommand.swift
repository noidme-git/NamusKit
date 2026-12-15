import NamusCheck
import NamusSyntax

/// `namus check`: checks each folder it is given as a project, reads each source file it is given for its syntax,
/// and reports their diagnostics. ``SourceFiles`` lists and reads the files.
///
/// A folder is a project's folder (spec 8.3): every file in it and in the folders inside it, names that start with
/// `.` left out, is checked as chapter 8 says, as a debug build (7.3), with the vocabulary of 12.3 until the tool
/// reads a host's vocabulary file. A source file given by its path is read alone, for its lexical and syntax
/// errors. A path that names nothing, a file given by a path that doesn't end in `.nms`, or a file the command
/// can't read, stops the run before anything is reported.
struct CheckCommand {
    /// Where the files are read from.
    let fileSystem: any FileSystem

    /// Checks what `paths` name and reports their diagnostics: as text (spec 7.9), or as JSON (7.10). The status is 1
    /// when any diagnostic is an error, and 2 when a path can't be read.
    func run(paths: [String], json: Bool) -> CommandResult {
        let files = SourceFiles(fileSystem: fileSystem, selection: .projectFiles)
        var diagnostics: [Diagnostic] = []
        do throws(SourceFiles.Refusal) {
            for root in try files.roots(at: paths) {
                switch root {
                case .folder(let sources, let prefix):
                    let project = try sources.map { source throws(SourceFiles.Refusal) in
                        ProjectFile(path: source.inFolder, bytes: try files.bytes(of: source))
                    }
                    let checked = Checker.check(project, with: .conformance, for: .debug)
                    diagnostics += checked.diagnostics.map { $0.filed(under: prefix) }
                case .file(let source):
                    let file = SourceFile(path: source.reported, bytes: try files.bytes(of: source))
                    diagnostics += Parser.parse(file).diagnostics
                }
            }
        } catch {
            return .refused(error.message)
        }
        return .reporting(diagnostics, json: json)
    }
}

extension Diagnostic {
    /// The diagnostic, with its file and its related places' files under `prefix`, a folder's path as given.
    fileprivate func filed(under prefix: String) -> Diagnostic {
        guard !prefix.isEmpty else { return self }
        let related = related.map { Related(file: prefix + $0.file, location: $0.location, note: $0.note) }
        return Diagnostic(code, severity, file: prefix + file, at: location, rule: rule, found: found,
                          candidates: candidates, related: related, fix: fix, message: message)
    }
}
