@testable import namus

/// Files held in memory, for the command's tests: each file by its path, folders implied by the paths in them.
struct MemoryFileSystem: FileSystem {
    /// A path that names no file.
    struct Missing: Error {
        let path: String
    }

    /// The files, by path, folders joined by `/`.
    let files: [String: [UInt8]]

    init(_ files: [String: String]) {
        self.files = files.mapValues { Array($0.utf8) }
    }

    init(bytes files: [String: [UInt8]]) {
        self.files = files
    }

    func kind(of path: String) -> FileKind? {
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
}
