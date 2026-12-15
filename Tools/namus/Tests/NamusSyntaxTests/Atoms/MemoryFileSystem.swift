import Synchronization
@testable import namus

/// Files held in memory, for the command's tests: each file by its path, folders implied by the paths in them. A
/// write replaces a file's bytes, and copies of the value share the files, so a test sees what a command wrote.
///
/// A test can make the disk refuse to write some files, and can stand in for an editor that saves a file just after
/// the command has read it.
struct MemoryFileSystem: FileSystem, FileWriting {
    /// A path that names no file.
    struct Missing: Error {
        let path: String
    }

    /// Why a write to one of ``State/refused`` fails.
    static let refusal = WriteRefusal(reason: "the disk refused it")

    /// The files and what happens to them, shared by the copies of the value.
    private struct State {
        /// The files, by path.
        var files: [String: [UInt8]]
        /// The paths whose writes are refused.
        let refused: Set<String>
        /// The bytes an editor saves in a file just after it is first read, by path.
        var savedAfterRead: [String: [UInt8]]
    }

    /// The state, behind a lock.
    private final class Store: Sendable {
        let state: Mutex<State>

        init(_ state: State) {
            self.state = Mutex(state)
        }
    }

    private let store: Store

    /// The files, by path, folders joined by `/`.
    var files: [String: [UInt8]] { store.state.withLock { $0.files } }

    /// Files with `files`' texts. A write to a path in `refusingWritesTo` fails, and the file at a path in
    /// `savedAfterRead` takes that text just after its first read, as an editor saving it would.
    init(_ files: [String: String], refusingWritesTo refused: Set<String> = [],
         savedAfterRead: [String: String] = [:]) {
        store = Store(State(files: files.mapValues { Array($0.utf8) }, refused: refused,
                            savedAfterRead: savedAfterRead.mapValues { Array($0.utf8) }))
    }

    init(bytes files: [String: [UInt8]]) {
        store = Store(State(files: files, refused: [], savedAfterRead: [:]))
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
        let read = store.state.withLock { (state: inout State) -> [UInt8]? in
            let bytes = state.files[path]
            if let saved = state.savedAfterRead.removeValue(forKey: path) { state.files[path] = saved }
            return bytes
        }
        guard let read else { throw Missing(path: path) }
        return Array(read.prefix(limit))
    }

    func write(_ bytes: [UInt8], to path: String, replacing original: [UInt8]) throws(WriteRefusal) {
        try store.state.withLock { (state: inout State) throws(WriteRefusal) in
            guard let current = state.files[path] else { throw WriteRefusal(reason: "it names no file") }
            guard !state.refused.contains(path) else { throw Self.refusal }
            guard current == original else { throw WriteRefusal(reason: "it changed while it was formatted") }
            state.files[path] = bytes
        }
    }

    /// The text of the file at `path`, if there is one.
    func text(of path: String) -> String? {
        files[path].map { String(decoding: $0, as: UTF8.self) }
    }
}
