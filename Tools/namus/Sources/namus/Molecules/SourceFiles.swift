import NamusCheck
import NamusSyntax

/// The files the paths of `namus check` and `namus fmt` name, each with the path it is reported by (spec 7.1),
/// and their bytes.
///
/// A folder is read with the folders inside it, and names that start with `.` are skipped. Which of a folder's
/// files are read is the command's ``Selection``: `fmt` reads the source files, `check` every file a project holds.
/// A folder given alone is the project's folder, and its files are reported by their paths from it, folders joined
/// by `/`. When several paths are given, a folder's files are reported under the folder's path as given, so two
/// folders' files never share a name. A file given by its path is reported by that path. A path that names
/// nothing, or a file given by a path that doesn't end in `.nms`, is refused.
struct SourceFiles {
    /// Which of a folder's files are read.
    enum Selection: Sendable {
        /// The source files, whose names end in `.nms`: what `fmt` formats.
        case sourceFiles
        /// Every file, source and resource: what a project holds (8.3), which `check` checks.
        case projectFiles
    }

    /// A file to read: the path it is reported by, its path from the folder given, and the path it is read from.
    struct Source: Hashable, Sendable {
        /// The path diagnostics name it by.
        let reported: String
        /// Its path from the folder given, folders joined by `/`: its path in a project (8.3). A file given by its
        /// path has that path.
        let inFolder: String
        /// The path it is read from.
        let path: String
    }

    /// What one of the paths given names, with the files read from it.
    enum Root: Sendable {
        /// A folder: the files read from it and the folders inside it, in the order of their paths, and what their
        /// reported paths start with, the folder's path as given and a `/` when several paths are given, else
        /// nothing.
        case folder([Source], reportedUnder: String)
        /// A source file given by its path.
        case file(Source)

        /// The files read from what the path names.
        var sources: [Source] {
            switch self {
            case .folder(let sources, _): sources
            case .file(let source): [source]
            }
        }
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
    /// Which of a folder's files are read.
    let selection: Selection

    /// What each of `paths` names, in the order given, with the files read from it.
    func roots(at paths: [String]) throws(Refusal) -> [Root] {
        var roots: [Root] = []
        for path in paths { roots.append(try root(at: path, isAlone: paths.count == 1)) }
        return roots
    }

    /// The files `paths` name, each path's in the order of their paths.
    func sources(at paths: [String]) throws(Refusal) -> [Source] {
        try roots(at: paths).flatMap(\.sources)
    }

    /// The bytes of `source`: its first bytes, enough for a check to say when it is too large for a file of its kind.
    func bytes(of source: Source) throws(Refusal) -> [UInt8] {
        guard let bytes = try? fileSystem.bytes(of: source.path, upTo: ProjectFile.mostBytesRead(at: source.path))
        else {
            throw Refusal(message: "can't read \(source.path)")
        }
        return bytes
    }

    /// What `path` names. A folder's files are reported by their paths from it when `path` is `isAlone`, the only
    /// path given, and under `path` otherwise.
    private func root(at path: String, isAlone: Bool) throws(Refusal) -> Root {
        switch fileSystem.kind(of: path) {
        case .file?:
            guard path.hasSuffix(Self.sourceEnding) else {
                throw Refusal(message: "\(path) is not a source file: its name doesn't end in \(Self.sourceEnding)")
            }
            return .file(Source(reported: path, inFolder: path, path: path))
        case .folder?:
            let prefix = isAlone ? "" : path.hasSuffix("/") ? path : path + "/"
            return .folder(try sources(inFolder: path, from: "", reportedUnder: prefix), reportedUnder: prefix)
        case nil:
            throw Refusal(message: "no such file or folder: \(path)")
        }
    }

    /// The files in the folder at `path` and the folders inside it that ``selection`` reads, each with `inFolder`
    /// and its path from this folder, reported under `prefix`, in the order of their names.
    private func sources(
        inFolder path: String, from inFolder: String, reportedUnder prefix: String
    ) throws(Refusal) -> [Source] {
        guard let names = try? fileSystem.entries(ofFolder: path) else {
            throw Refusal(message: "can't list \(path)")
        }
        let folder = path.hasSuffix("/") ? path : path + "/"
        var found: [Source] = []
        for name in names.sorted() where !name.hasPrefix(".") {
            switch fileSystem.kind(of: folder + name) {
            case .file? where selection == .projectFiles || name.hasSuffix(Self.sourceEnding):
                found.append(Source(reported: prefix + inFolder + name, inFolder: inFolder + name, path: folder + name))
            case .folder?:
                found += try sources(inFolder: folder + name, from: inFolder + name + "/", reportedUnder: prefix)
            default:
                break
            }
        }
        return found
    }
}
