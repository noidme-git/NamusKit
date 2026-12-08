import Foundation

/// Files saved under paths relative to the store, such as "drafts/today.json".
///
/// A path is names joined by "/". It can't start or end with a slash, have an empty name in it, or have a name that
/// starts with a dot, so no path can leave the store or name a hidden file; any other path throws
/// ``CoreError/invalidPath(_:)``. Directories come into being as paths need them, and go with ``remove(_:)``.
///
/// Letter case is up to where the files are kept: in memory and on iPhone, "Note.txt" and "note.txt" are two files,
/// but the Mac's usual disks ignore case, so there they're one. Use lowercase names, so a path means the same file
/// everywhere.
///
/// Files are read and written whole, which suits documents, caches and small media; stream larger files from
/// ``DiskFileStore/url(for:)``. ``DiskFileStore`` keeps files on disk, and ``InMemoryFileStore`` in memory for tests.
///
/// Besides the errors each method names, a store can fail in ways of its own: ``CoreError/deviceLocked`` while its
/// files are protected and the device is locked, ``CoreError/permissionDenied``, ``CoreError/outOfSpace``, or
/// ``CoreError/unexpected(domain:code:)``.
public protocol FileStore: Sendable {
    /// The contents of the file at `path`, or nil when there's no file there.
    ///
    /// - Throws: ``CoreError/invalidPath(_:)``; ``CoreError/pathConflict(_:)`` when `path` is a directory; or a failure
    ///   of the store's own, such as ``CoreError/deviceLocked``.
    func load(_ path: String) throws -> Data?

    /// Saves `data` to the file at `path` in one step, creating the directories on the way.
    ///
    /// A reader sees the old contents or the new, never part of them.
    ///
    /// - Throws: ``CoreError/invalidPath(_:)``; ``CoreError/pathConflict(_:)`` when `path` is a directory or runs
    ///   through a file; ``CoreError/outOfSpace``; or a failure of the store's own, such as ``CoreError/deviceLocked``.
    func save(_ data: Data, to path: String) throws

    /// Removes the file or directory at `path`, with everything in it. Does nothing when there's nothing there.
    ///
    /// - Throws: ``CoreError/invalidPath(_:)``, or a failure of the store's own, such as
    ///   ``CoreError/permissionDenied``.
    func remove(_ path: String) throws

    /// The names of the files and directories directly inside the directory at `path`, sorted; an empty path lists
    /// the top of the store. Empty when there's no directory there.
    ///
    /// - Throws: ``CoreError/invalidPath(_:)``; ``CoreError/pathConflict(_:)`` when `path` is a file; or a failure of
    ///   the store's own, such as ``CoreError/deviceLocked``.
    func contentsOfDirectory(at path: String) throws -> [String]

    /// Removes every file and directory in the store, all it can before throwing.
    ///
    /// - Throws: A failure of the store's own, such as ``CoreError/permissionDenied``.
    func removeAll() throws
}

/// The rules every file store applies to paths, so a path one store accepts, every store accepts. Whether letter
/// case tells names apart is up to where the files are kept (see ``FileStore``).
enum StorePath {
    /// The names `path` is made of.
    ///
    /// - Throws: ``CoreError/invalidPath(_:)`` when `path` is empty, starts or ends with a slash, has an empty name,
    ///   a name starting with a dot, or a NUL character.
    static func names(in path: String) throws -> [String] {
        let names = path.split(separator: "/", omittingEmptySubsequences: false)
        let isValid = names.allSatisfy { name in
            !name.isEmpty && !name.hasPrefix(".") && !name.contains("\0")
        }
        guard isValid else { throw CoreError.invalidPath(path) }
        return names.map(String.init)
    }

    /// The paths of the directories that `path` runs through, outermost first: "a", "a/b" for "a/b/c".
    static func ancestors(of names: [String]) -> [String] {
        names.indices.dropLast().map { names[...$0].joined(separator: "/") }
    }
}
