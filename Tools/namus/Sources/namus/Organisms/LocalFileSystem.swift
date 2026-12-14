import Foundation

/// The disk, as the command reads it. A link is read as what it names, except that a folder's entries leave out every
/// link to a folder, so a link that loops back can't make the command read forever. Only regular files and folders
/// are read: a device or a pipe is nothing the command reads.
struct LocalFileSystem: FileSystem {
    /// A file the disk didn't give.
    struct Unreadable: Error {
        /// The file's path.
        let path: String
    }

    func kind(of path: String) -> FileKind? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return switch info.st_mode & S_IFMT {
        case S_IFREG: .file
        case S_IFDIR: .folder
        default: nil
        }
    }

    func entries(ofFolder path: String) throws -> [String] {
        let folder = path.hasSuffix("/") ? path : path + "/"
        return try FileManager.default.contentsOfDirectory(atPath: path).filter { !isLinkToFolder(folder + $0) }
    }

    func bytes(of path: String, upTo limit: Int) throws -> [UInt8] {
        guard let handle = FileHandle(forReadingAtPath: path) else { throw Unreadable(path: path) }
        defer { try? handle.close() }
        return Array(try handle.read(upToCount: limit) ?? Data())
    }

    /// Whether `path` names a link, and the link names a folder.
    private func isLinkToFolder(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK && kind(of: path) == .folder
    }
}
