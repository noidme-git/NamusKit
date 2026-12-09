import Foundation
import Synchronization

/// A file store that keeps its files in memory, for tests and previews.
///
/// It follows the same path rules as ``DiskFileStore`` and fails in the same ways, a file where a directory is needed
/// included, so code tested against it behaves the same on disk. Names compare exactly, as on iPhone: on the Mac's
/// usual disks, which ignore letter case, "Note.txt" and "note.txt" are one file, so use lowercase names. It forgets
/// everything when it's released.
public final class InMemoryFileStore: FileStore {
    /// The files, by path. Directories exist while a file path runs through them.
    private let files = Mutex<[String: Data]>([:])

    /// Creates an empty store.
    public init() {}

    /// The contents of the file at `path`, or nil when there's no file there.
    public func load(_ path: String) throws -> Data? {
        _ = try StorePath.names(in: path)
        return try files.withLock { files in
            if let data = files[path] { return data }
            if Self.hasDirectory(at: path, in: files) { throw CoreError.pathConflict(path) }
            return nil
        }
    }

    /// Saves `data` to the file at `path`.
    public func save(_ data: Data, to path: String) throws {
        let names = try StorePath.names(in: path)
        try files.withLock { files in
            let runsThroughFile = StorePath.ancestors(of: names).contains { files[$0] != nil }
            if runsThroughFile || Self.hasDirectory(at: path, in: files) {
                throw CoreError.pathConflict(path)
            }
            files[path] = data
        }
    }

    /// Removes the file or directory at `path`, with everything in it. Does nothing when there's nothing there.
    public func remove(_ path: String) throws {
        _ = try StorePath.names(in: path)
        files.withLock { files in
            files[path] = nil
            files = files.filter { !$0.key.hasPrefix(path + "/") }
        }
    }

    /// The names of the files and directories directly inside the directory at `path`, sorted.
    public func contentsOfDirectory(at path: String) throws -> [String] {
        if !path.isEmpty {
            _ = try StorePath.names(in: path)
        }
        let prefix = path.isEmpty ? "" : path + "/"
        return try files.withLock { files in
            if !path.isEmpty, files[path] != nil { throw CoreError.pathConflict(path) }
            var names = Set<String>()
            for filePath in files.keys where filePath.hasPrefix(prefix) {
                names.insert(String(filePath.dropFirst(prefix.count).prefix { $0 != "/" }))
            }
            return names.sorted()
        }
    }

    /// Removes every file and directory.
    public func removeAll() {
        files.withLock { $0.removeAll() }
    }

    /// Whether a file path runs through `path`, which makes `path` a directory.
    private static func hasDirectory(at path: String, in files: [String: Data]) -> Bool {
        let prefix = path + "/"
        return files.keys.contains { $0.hasPrefix(prefix) }
    }
}
