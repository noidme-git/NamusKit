import Foundation
import NamusKitCore
import SQLite3

/// Where an index's database lives, and how it's created, opened and deleted.
struct IndexFile {
    /// The suffixes of the files SQLite keeps beside a database, named after it.
    private static let companionSuffixes = ["-journal", "-wal", "-shm"]

    /// Where the database is.
    let storage: SearchIndex.Storage

    /// Whether the database exists. One in memory always does: opening makes it.
    func exists() throws(SearchError) -> Bool {
        guard case .file(let path, let store) = storage else { return true }
        return FileManager.default.fileExists(atPath: try url(of: path, in: store).path(percentEncoded: false))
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
    func remove() throws(SearchError) {
        guard case .file(let path, let store) = storage else { return }
        var isDirectory: ObjCBool = false
        let location = try url(of: path, in: store).path(percentEncoded: false)
        if FileManager.default.fileExists(atPath: location, isDirectory: &isDirectory), isDirectory.boolValue {
            throw .invalidPath(path)
        }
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
