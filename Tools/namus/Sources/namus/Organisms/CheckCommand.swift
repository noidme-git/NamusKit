import NamusCheck
import NamusSyntax

/// `namus check`: checks each folder it is given as a project, reads each source file it is given for its syntax,
/// and reports their diagnostics.
///
/// A folder is a project's folder (spec 8.3): every file in it and in the folders inside it, names that start with
/// `.` left out, is checked as chapter 8 says, with the vocabulary of 12.3 until the tool reads a host's vocabulary
/// file. A folder given alone reports its files by their paths from it, folders joined by `/` (7.1). When several
/// paths are given, a folder's files are reported under the folder's path as given, so two folders' files never
/// share a name. A source file given by its path is read alone, for its lexical and syntax errors, and reported by
/// that path. A path that names nothing, or a file given by a path that doesn't end in `.nms`, stops the run before
/// anything is reported.
struct CheckCommand {
    /// Where the files are read from.
    let fileSystem: any FileSystem

    /// A path the command can't read, with what to tell the user.
    private struct Refusal: Error {
        let message: String
    }

    /// The ending of a source file's name.
    private static let sourceEnding = ".nms"

    /// Checks what `paths` name and reports their diagnostics: as text (spec 7.9), or as JSON (7.10). The status is 1
    /// when any diagnostic is an error, and 2 when a path can't be read.
    func run(paths: [String], json: Bool) -> CommandResult {
        var diagnostics: [Diagnostic] = []
        do throws(Refusal) {
            for path in paths {
                diagnostics += try self.diagnostics(at: path, isAlone: paths.count == 1)
            }
        } catch {
            return .refused(error.message)
        }
        let failed = diagnostics.contains { $0.severity == .error }
        return CommandResult(
            output: json ? Diagnostic.json(of: diagnostics) : Diagnostic.text(of: diagnostics),
            errorOutput: "",
            status: failed ? CommandResult.errorsFound : CommandResult.success
        )
    }

    /// The diagnostics of what `path` names: of a project, for a folder, reported by the paths from it when `path` is
    /// `isAlone`, the only path given, and under `path` otherwise; of the file alone, for a source file.
    private func diagnostics(at path: String, isAlone: Bool) throws(Refusal) -> [Diagnostic] {
        switch fileSystem.kind(of: path) {
        case .file?:
            guard path.hasSuffix(Self.sourceEnding) else {
                throw Refusal(message: "\(path) is not a source file: its name doesn't end in \(Self.sourceEnding)")
            }
            return Parser.parse(SourceFile(path: path, bytes: try bytes(of: path, as: path))).diagnostics
        case .folder?:
            let checked = Checker.check(try files(inFolder: path, from: ""), with: .conformance)
            let prefix = isAlone ? "" : path.hasSuffix("/") ? path : path + "/"
            return checked.diagnostics.map { $0.filed(under: prefix) }
        case nil:
            throw Refusal(message: "no such file or folder: \(path)")
        }
    }

    /// The files in the folder at `path` and the folders inside it, each with `prefix` and its path from the folder,
    /// in the order of their names.
    private func files(inFolder path: String, from prefix: String) throws(Refusal) -> [ProjectFile] {
        guard let names = try? fileSystem.entries(ofFolder: path) else {
            throw Refusal(message: "can't list \(path)")
        }
        let folder = path.hasSuffix("/") ? path : path + "/"
        var found: [ProjectFile] = []
        for name in names.sorted() where !name.hasPrefix(".") {
            switch fileSystem.kind(of: folder + name) {
            case .file?:
                found.append(ProjectFile(path: prefix + name, bytes: try bytes(of: folder + name, as: prefix + name)))
            case .folder?:
                found += try files(inFolder: folder + name, from: prefix + name + "/")
            case nil:
                break
            }
        }
        return found
    }

    /// The first bytes of the file at `path`, whose path in its project is `projectPath`: as many as a check reads.
    private func bytes(of path: String, as projectPath: String) throws(Refusal) -> [UInt8] {
        guard let bytes = try? fileSystem.bytes(of: path, upTo: ProjectFile.mostBytesRead(at: projectPath)) else {
            throw Refusal(message: "can't read \(path)")
        }
        return bytes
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
