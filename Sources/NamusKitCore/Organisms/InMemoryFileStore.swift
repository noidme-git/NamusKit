import Foundation
import Synchronization

/// A file store that keeps its files in memory, for tests and previews.
///
/// It follows the same path rules as ``DiskFileStore`` and fails in the same ways, a file where a directory is needed
/// included, so code tested against it behaves the same on disk. As on disk, a directory comes into being when a save
/// needs it and stays, empty or not, until it's removed. Names compare exactly, as on iPhone: on the Mac's usual
/// disks, which ignore letter case, "Note.txt" and "note.txt" are one file, so use lowercase names. It forgets
/// everything when it's released.
public final class InMemoryFileStore: FileStore {
    /// What the store holds: files by path, and the paths of its directories.
    private struct Contents {
        var files: [String: Data] = [:]
        var directories: Set<String> = []

        /// Whether `path` is inside the directory `directory`, at any depth; every path is inside the top's "".
        static func path(_ path: String, isInside directory: String) -> Bool {
            directory.isEmpty || path.hasPrefix(directory + "/")
        }
    }

    private let contents = Mutex(Contents())

    /// Creates an empty store.
    public init() {}

    /// The contents of the file at `path`, or nil when there's no file there.
    public func load(_ path: String) throws -> Data? {
        _ = try StorePath.names(in: path)
        return try contents.withLock { contents in
            if contents.directories.contains(path) { throw CoreError.pathConflict(path) }
            return contents.files[path]
        }
    }

    /// Saves `data` to the file at `path`, creating the directories on the way.
    public func save(_ data: Data, to path: String) throws {
        let names = try StorePath.names(in: path)
        let directories = StorePath.ancestors(of: names)
        try contents.withLock { contents in
            let runsThroughFile = directories.contains { contents.files[$0] != nil }
            if runsThroughFile || contents.directories.contains(path) {
                throw CoreError.pathConflict(path)
            }
            contents.directories.formUnion(directories)
            contents.files[path] = data
        }
    }

    /// Removes the file or directory at `path`, with everything in it. Does nothing when there's nothing there.
    public func remove(_ path: String) throws {
        _ = try StorePath.names(in: path)
        contents.withLock { contents in
            contents.files = contents.files.filter { $0.key != path && !Contents.path($0.key, isInside: path) }
            contents.directories = contents.directories.filter { $0 != path && !Contents.path($0, isInside: path) }
        }
    }

    /// The names of the files and directories directly inside the directory at `path`, sorted.
    public func contentsOfDirectory(at path: String) throws -> [String] {
        if !path.isEmpty {
            _ = try StorePath.names(in: path)
        }
        return try contents.withLock { contents in
            if contents.files[path] != nil { throw CoreError.pathConflict(path) }
            let inside = contents.files.keys.filter { Contents.path($0, isInside: path) }
                + contents.directories.filter { Contents.path($0, isInside: path) }
            let start = path.isEmpty ? 0 : path.count + 1
            return Set(inside.map { String($0.dropFirst(start).prefix { $0 != "/" }) }).sorted()
        }
    }

    /// Removes every file and directory.
    public func removeAll() {
        contents.withLock { $0 = Contents() }
    }
}
