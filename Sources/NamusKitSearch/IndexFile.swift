import Foundation
import NamusKitCore
import SQLite3

/// Which file a database is in: the volume, and the file's number on it. A file put in another's place, or made again
/// after it was deleted, is another file.
struct FileIdentity: Equatable {
    /// The identity of a database in memory, which no file has.
    static let inMemory = FileIdentity(volume: 0, number: 0)

    /// The volume the file is on.
    var volume: dev_t
    /// The file's number on its volume.
    var number: ino_t
}

/// Where an index's database lives, and how it's created, opened and deleted.
struct IndexFile {
    /// The suffixes of the files SQLite keeps beside a database, named after it.
    private static let companionSuffixes = ["-journal", "-wal", "-shm"]

    /// Where the database is.
    let storage: SearchIndex.Storage

    /// Which file the database is in now, or nil when there's none. A database in memory has an identity of its own,
    /// ``FileIdentity/inMemory``, as opening makes it.
    ///
    /// The system tells this while the device is locked too.
    ///
    /// - Throws: ``SearchError/invalidPath(_:)`` when the path names a directory, or runs through a file.
    func identity() throws(SearchError) -> FileIdentity? {
        guard case .file(let path, let store) = storage else { return .inMemory }
        let location = try url(of: path, in: store).path(percentEncoded: false)
        var status = stat()
        guard stat(location, &status) == 0 else {
            switch errno {
            case ENOENT: return nil
            case ENOTDIR: throw .invalidPath(path)
            case let number: throw .unexpected(domain: NSPOSIXErrorDomain, code: Int(number))
            }
        }
        guard status.st_mode & S_IFMT != S_IFDIR else { throw .invalidPath(path) }
        return FileIdentity(volume: status.st_dev, number: status.st_ino)
    }

    /// Creates the file, empty, which SQLite reads as an empty database. Saved through the store, it gets the store's
    /// protection class and backup setting, as do the directories on its way. Does nothing for a database in memory.
    func create() throws(SearchError) {
        guard case .file(let path, let store) = storage else { return }
        do {
            try store.save(Data(), to: path)
        } catch {
            throw SearchError(fileStoreError: error)
        }
    }

    /// Opens the database: the file, which must exist, with the store's protection class, which SQLite gives the files
    /// it keeps beside it too; or a new, empty database in memory.
    func open() throws(SearchError) -> Database {
        switch storage {
        case .inMemory:
            return try Database(path: ":memory:", flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        case .file(let path, let store):
            let flags = SQLITE_OPEN_READWRITE | Self.protectionFlag(for: store.protection)
            return try Database(path: url(of: path, in: store).path(percentEncoded: false), flags: flags)
        }
    }

    /// Deletes the file and the files SQLite keeps beside it, without opening them, so it works while the device is
    /// locked. Does nothing for a database in memory.
    ///
    /// Use it only when the file can't be used otherwise: another process writing to it at the time loses the write.
    func remove() throws(SearchError) {
        guard case .file(let path, let store) = storage else { return }
        // Refuses a directory at the path.
        _ = try identity()
        for name in [path] + Self.companionSuffixes.map({ path + $0 }) {
            do {
                try store.remove(name)
            } catch {
                throw SearchError(fileStoreError: error)
            }
        }
    }

    private func url(of path: String, in store: DiskFileStore) throws(SearchError) -> URL {
        do {
            return try store.url(for: path)
        } catch {
            throw SearchError(fileStoreError: error)
        }
    }

    /// The flag that opens a database with a data protection class, or 0 for the system's choice.
    static func protectionFlag(for protection: FileProtectionType?) -> Int32 {
        guard let protection else { return 0 }
        switch protection {
        case .complete: return SQLITE_OPEN_FILEPROTECTION_COMPLETE
        case .completeUnlessOpen: return SQLITE_OPEN_FILEPROTECTION_COMPLETEUNLESSOPEN
        case .completeUntilFirstUserAuthentication:
            return SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        case .none: return SQLITE_OPEN_FILEPROTECTION_NONE
        default: return 0
        }
    }
}
