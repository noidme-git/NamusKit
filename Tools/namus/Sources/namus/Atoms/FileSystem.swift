/// What a path names, for the command.
enum FileKind: Hashable, Sendable {
    /// A file the command can read.
    case file
    /// A folder the command can list.
    case folder
}

/// What the command reads, by path: whether a path names a file or a folder, a folder's entries, and a file's first
/// bytes. The tool reads the disk; a test reads files it holds in memory.
protocol FileSystem: Sendable {
    /// Whether `path` names a file, a folder, or nothing the command reads.
    func kind(of path: String) -> FileKind?

    /// The names of the entries of the folder at `path`, in any order.
    func entries(ofFolder path: String) throws -> [String]

    /// At most `limit` bytes from the start of the file at `path`.
    func bytes(of path: String, upTo limit: Int) throws -> [UInt8]
}
