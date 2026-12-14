import Synchronization
@testable import namus

/// Files held in memory, for the command's tests: each file by its path, folders implied by the paths in them. A
/// write replaces a file's bytes, and copies of the value share the files, so a test sees what a command wrote.
struct MemoryFileSystem: FileSystem, FileWriting {
    /// A path that names no file.
    struct Missing: Error {
        let path: String
    }

    /// The files, shared by the copies of the value.
    private final class Store: Sendable {
        let files: Mutex<[String: [UInt8]]>

        init(_ files: [String: [UInt8]]) {
            self.files = Mutex(files)
        }
    }

    private let store: Store

    /// The files, by path, folders joined by `/`.
    var files: [String: [UInt8]] { store.files.withLock { $0 } }

    init(_ files: [String: String]) {
        store = Store(files.mapValues { Array($0.utf8) })
    }

    init(bytes files: [String: [UInt8]]) {
        store = Store(files)
    }

    func kind(of path: String) -> FileKind? {
        let files = files
        if files[path] != nil { return .file }
        let folder = path.hasSuffix("/") ? path : path + "/"
        return files.keys.contains { $0.hasPrefix(folder) } ? .folder : nil
    }

    func entries(ofFolder path: String) throws -> [String] {
        let folder = path.hasSuffix("/") ? path : path + "/"
        let names = files.keys.filter { $0.hasPrefix(folder) }.map { $0.dropFirst(folder.count).prefix { $0 != "/" } }
        return Set(names).map(String.init)
    }

    func bytes(of path: String, upTo limit: Int) throws -> [UInt8] {
        guard let bytes = files[path] else { throw Missing(path: path) }
        return Array(bytes.prefix(limit))
    }

    func write(_ bytes: [UInt8], to path: String) throws(WriteRefusal) {
        try store.files.withLock { (files: inout [String: [UInt8]]) throws(WriteRefusal) in
            guard files[path] != nil else { throw WriteRefusal(reason: "it names no file") }
            files[path] = bytes
        }
    }

    /// The text of the file at `path`, if there is one.
    func text(of path: String) -> String? {
        files[path].map { String(decoding: $0, as: UTF8.self) }
    }
}
