import Foundation
import NamusKitCore
import SQLite3

/// What went wrong in a search index.
public enum SearchError: Error, Equatable, Sendable {
    /// The index file is protected and the device is locked. Try again after the person unlocks it.
    case locked

    /// The device has no room left to save.
    case outOfSpace

    /// Another process, such as an app extension, held the index file longer than the index waits for it. Try again.
    case busy

    /// The index file couldn't be read: it was damaged, or a version of this kit that lays the file out differently
    /// wrote it.
    ///
    /// The index has already replaced the file with an empty one, and the call that found it did nothing else. Add the
    /// documents again.
    case unreadableIndex

    /// The file at the index's path is a database this kit didn't make. The index leaves it as it is: give the index a
    /// path of its own.
    case notAnIndex

    /// The index's path can't name a file in its store: it's empty, starts or ends with a slash, has a name that starts
    /// with a dot, or names a directory.
    case invalidPath(String)

    /// SQLite or the file system failed in a way this kit doesn't recognise. The domain and code say how, as an
    /// `NSError` would; SQLite's own failures have the domain "SQLite" and its extended result code.
    case unexpected(domain: String, code: Int)
}

extension SearchError {
    /// The domain of the errors SQLite reports itself.
    static let sqliteDomain = "SQLite"

    /// The error for a SQLite result code, and for the failures that come from the file system, the system's error
    /// number.
    init(sqliteCode code: Int32, systemErrorNumber: Int32) {
        switch code & 0xFF {
        case SQLITE_BUSY:
            self = .busy
        case SQLITE_FULL:
            self = .outOfSpace
        case SQLITE_CORRUPT, SQLITE_NOTADB:
            self = .unreadableIndex
        case SQLITE_IOERR, SQLITE_CANTOPEN, SQLITE_PERM, SQLITE_AUTH:
            // A file under data protection can't be opened or read while the device is locked: the system says so with
            // EPERM.
            switch systemErrorNumber {
            case EPERM: self = .locked
            case ENOSPC: self = .outOfSpace
            default: self = .unexpected(domain: Self.sqliteDomain, code: Int(code))
            }
        default:
            self = .unexpected(domain: Self.sqliteDomain, code: Int(code))
        }
    }

    /// The error for a failure of the file store that keeps the index's file.
    init(fileStoreError error: any Error) {
        guard let error = error as? CoreError else {
            let nsError = error as NSError
            self = .unexpected(domain: nsError.domain, code: nsError.code)
            return
        }
        switch error {
        case .locked:
            self = .locked
        case .outOfSpace:
            self = .outOfSpace
        case .invalidPath(let path), .pathConflict(let path):
            self = .invalidPath(path)
        case .unexpected(let domain, let code):
            self = .unexpected(domain: domain, code: code)
        case .missingEntitlement:
            let nsError = error as NSError
            self = .unexpected(domain: nsError.domain, code: nsError.code)
        }
    }
}
