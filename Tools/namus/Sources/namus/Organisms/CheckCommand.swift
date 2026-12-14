import NamusSyntax

/// `namus check`: reads every source file under the paths it is given, and reports their diagnostics.
///
/// A folder is read with the folders inside it. A folder given alone is the project's folder, and its files are
/// reported by their paths from it, folders joined by `/` (spec 7.1). When several paths are given, a folder's files
/// are reported under the folder's path as given, so two folders' files never share a name. A file given by its path
/// is reported by that path. Only `.nms` files are read from a folder, and names that start with `.` are skipped. A
/// path that names nothing, or a file given by a path that doesn't end in `.nms`, stops the run before anything is
/// reported.
struct CheckCommand {
    /// Where the files are read from.
    let fileSystem: any FileSystem

    /// A source file to read: the path it is reported by, and the path it is read from.
    private struct Source {
        let reported: String
        let path: String
    }

    /// A path the command can't read, with what to tell the user.
    private struct Refusal: Error {
        let message: String
    }

    /// The ending of a source file's name.
    private static let sourceEnding = ".nms"

    /// Reads the files under `paths` and reports their diagnostics: as text (spec 7.9), or as JSON (7.10). The status
    /// is 1 when any diagnostic is an error, and 2 when a path can't be read.
    func run(paths: [String], json: Bool) -> CommandResult {
        var diagnostics: [Diagnostic] = []
        do throws(Refusal) {
            for path in paths {
                for source in try sources(at: path, isAlone: paths.count == 1) {
                    diagnostics += try self.diagnostics(of: source)
                }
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

    /// The diagnostics of one source file: its first bytes, enough for the lexer to say when it is too large.
    private func diagnostics(of source: Source) throws(Refusal) -> [Diagnostic] {
        guard let bytes = try? fileSystem.bytes(of: source.path, upTo: Lexer.maximumFileBytes + 1) else {
            throw Refusal(message: "can't read \(source.path)")
        }
        return Parser.parse(SourceFile(path: source.reported, bytes: bytes)).diagnostics
    }

    /// The source files `path` names. A folder's files are reported by their paths from it when `path` is `isAlone`,
    /// the only path given, and under `path` otherwise.
    private func sources(at path: String, isAlone: Bool) throws(Refusal) -> [Source] {
        switch fileSystem.kind(of: path) {
        case .file?:
            guard path.hasSuffix(Self.sourceEnding) else {
                throw Refusal(message: "\(path) is not a source file: its name doesn't end in \(Self.sourceEnding)")
            }
            return [Source(reported: path, path: path)]
        case .folder?:
            let prefix = isAlone ? "" : path.hasSuffix("/") ? path : path + "/"
            return try sources(inFolder: path, reportedUnder: prefix)
        case nil:
            throw Refusal(message: "no such file or folder: \(path)")
        }
    }

    /// The source files in the folder at `path` and the folders inside it, each reported by `prefix` and its path from
    /// the folder, in the order of their names.
    private func sources(inFolder path: String, reportedUnder prefix: String) throws(Refusal) -> [Source] {
        guard let names = try? fileSystem.entries(ofFolder: path) else {
            throw Refusal(message: "can't list \(path)")
        }
        let folder = path.hasSuffix("/") ? path : path + "/"
        var found: [Source] = []
        for name in names.sorted() where !name.hasPrefix(".") {
            switch fileSystem.kind(of: folder + name) {
            case .file? where name.hasSuffix(Self.sourceEnding):
                found.append(Source(reported: prefix + name, path: folder + name))
            case .folder?:
                found += try sources(inFolder: folder + name, reportedUnder: prefix + name + "/")
            default:
                break
            }
        }
        return found
    }
}
