import NamusSyntax

/// The source files the paths of `namus check` and `namus fmt` name, each with the path it is reported by (spec 7.1),
/// and their bytes.
///
/// A folder is read with the folders inside it. A folder given alone is the project's folder, and its files are
/// reported by their paths from it, folders joined by `/`. When several paths are given, a folder's files are reported
/// under the folder's path as given, so two folders' files never share a name. A file given by its path is reported by
/// that path. Only `.nms` files are read from a folder, and names that start with `.` are skipped. A path that names
/// nothing, or a file given by a path that doesn't end in `.nms`, is refused.
struct SourceFiles {
    /// A source file to read: the path it is reported by, and the path it is read from.
    struct Source: Hashable, Sendable {
        /// The path diagnostics name it by.
        let reported: String
        /// The path it is read from.
        let path: String
    }

    /// A path the command can't read or write, with what to tell the user.
    struct Refusal: Error {
        /// What to tell the user.
        let message: String
    }

    /// The ending of a source file's name.
    private static let sourceEnding = ".nms"

    /// Where the files are read from.
    let fileSystem: any FileSystem

    /// The source files `paths` name, each path's in the order of their names.
    func sources(at paths: [String]) throws(Refusal) -> [Source] {
        var found: [Source] = []
        for path in paths { found += try sources(at: path, isAlone: paths.count == 1) }
        return found
    }

    /// The bytes of `source`: its first bytes, enough for the lexer to say when it is too large.
    func bytes(of source: Source) throws(Refusal) -> [UInt8] {
        guard let bytes = try? fileSystem.bytes(of: source.path, upTo: Lexer.maximumFileBytes + 1) else {
            throw Refusal(message: "can't read \(source.path)")
        }
        return bytes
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
