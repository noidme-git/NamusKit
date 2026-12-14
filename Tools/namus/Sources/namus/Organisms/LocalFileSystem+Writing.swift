import Foundation

extension LocalFileSystem: FileWriting {
    /// A file the disk didn't let the command write.
    struct Unwritable: Error {
        /// The file's path.
        let path: String
    }

    /// Writes `bytes` over the file at `path` and cuts it to their length. The file stays the same file: its
    /// permissions and the links to it are kept, and a link is written through to what it names.
    func write(_ bytes: [UInt8], to path: String) throws {
        guard kind(of: path) == .file, let handle = FileHandle(forWritingAtPath: path) else {
            throw Unwritable(path: path)
        }
        defer { try? handle.close() }
        try handle.write(contentsOf: bytes)
        try handle.truncate(atOffset: UInt64(bytes.count))
    }
}
