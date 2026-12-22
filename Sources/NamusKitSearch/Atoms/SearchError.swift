import Foundation
import NamusKitCore
import SQLite3

/// What went wrong in a search index.
public enum SearchError: Error, Equatable, Sendable {
    /// The index file is protected and the device is locked. Try again after the person unlocks it.
    case deviceLocked

    /// The system refused access to the index file, and unlocking the device won't change that: a file locked against
    /// changes, a directory the app may not write to, or, on the Mac, a sandbox or privacy setting.
    case permissionDenied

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

    /// The task that asked for a search was cancelled, and the search stopped before it finished.
    case cancelled

    /// The index's path can't name a file in its store: it's empty, starts or ends with a slash, has a name that starts
    /// with a dot, or names a directory.
    case invalidPath(String)

    /// SQLite or the file system failed in a way this kit doesn't recognise. The domain and code say how, as an
    /// `NSError` would; SQLite's own failures have the domain "SQLite" and its extended result code.
    case unexpected(domain: String, code: Int)
}

extension SearchError: LoggableError {
    /// The case, and for an error the kit doesn't recognise, its domain and code. Never a path.
    public var logDescription: String {
        switch self {
        case .deviceLocked: "SearchError.deviceLocked"
        case .permissionDenied: "SearchError.permissionDenied"
        case .outOfSpace: "SearchError.outOfSpace"
        case .busy: "SearchError.busy"
        case .unreadableIndex: "SearchError.unreadableIndex"
        case .notAnIndex: "SearchError.notAnIndex"
        case .cancelled: "SearchError.cancelled"
        case .invalidPath: "SearchError.invalidPath"
        case .unexpected(let domain, let code): "SearchError.unexpected \(domain) \(code)"
        }
    }
}

extension SearchError {
    /// The domain of the errors SQLite reports itself.
    static let sqliteDomain = "SQLite"

    /// The extended result codes with which SQLite says an open database's file was deleted, moved or replaced:
    /// `SQLITE_IOERR_VNODE`, from the system's SQLite, and `SQLITE_READONLY_DBMOVED`, which refuses to write to it.
    private static let movedFileCodes: Set<Int32> = [SQLITE_IOERR | (27 << 8), SQLITE_READONLY | (4 << 8)]

    /// Whether SQLite found the file of the database it was using deleted, moved or replaced since it opened it.
    var isMovedFile: Bool {
        guard case .unexpected(Self.sqliteDomain, let code) = self else { return false }
        return Self.movedFileCodes.contains(Int32(truncatingIfNeeded: code))
    }

    /// The error for SQLite's `failure`: by its result code, and for the failures that come from the file system, by
    /// the system's error number.
    ///
    /// - Parameter isProtectedWhileLocked: Whether data protection can explain the system refusing the file (see
    ///   ``IndexFile/isProtectedWhileLocked``). Only then is a refusal ``deviceLocked``; otherwise it's
    ///   ``permissionDenied``, which no unlock changes.
    init(_ failure: SQLiteFailure, isProtectedWhileLocked: Bool) {
        let code = failure.code
        if Self.movedFileCodes.contains(code) {
            // Said before the system's error number is read: it may be left over from another call.
            self = .unexpected(domain: Self.sqliteDomain, code: Int(code))
            return
        }
        switch failure.primaryCode {
        case SQLITE_BUSY:
            self = .busy
        case SQLITE_INTERRUPT:
            self = .cancelled
        case SQLITE_FULL:
            self = .outOfSpace
        case SQLITE_CORRUPT, SQLITE_NOTADB:
            self = .unreadableIndex
        case SQLITE_IOERR, SQLITE_CANTOPEN, SQLITE_PERM, SQLITE_AUTH:
            self = Self.fileSystemError(
                sqliteCode: code,
                systemErrorNumber: failure.systemErrorNumber,
                isProtectedWhileLocked: isProtectedWhileLocked
            )
        default:
            self = .unexpected(domain: Self.sqliteDomain, code: Int(code))
        }
    }

    /// The error for a SQLite failure that came from the file system, by the system's error number.
    private static func fileSystemError(
        sqliteCode code: Int32,
        systemErrorNumber: Int32,
        isProtectedWhileLocked: Bool
    ) -> SearchError {
        // A file under data protection can't be opened or read while the device is locked: the system says so with
        // EPERM, as it does for a file locked against changes, a sandbox or a privacy setting, which no unlock changes.
        switch systemErrorNumber {
        case EPERM where isProtectedWhileLocked: .deviceLocked
        case EPERM, EACCES: .permissionDenied
        case ENOSPC: .outOfSpace
        default: .unexpected(domain: sqliteDomain, code: Int(code))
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
        case .deviceLocked:
            self = .deviceLocked
        case .permissionDenied:
            self = .permissionDenied
        case .outOfSpace:
            self = .outOfSpace
        case .invalidPath(let path), .pathConflict(let path):
            self = .invalidPath(path)
        case .unexpected(let domain, let code):
            self = .unexpected(domain: domain, code: code)
        case .missingEntitlement, .timedOut:
            // Failures of other stores and of data wipes, which a file store doesn't report.
            let nsError = error as NSError
            self = .unexpected(domain: nsError.domain, code: nsError.code)
        }
    }
}
