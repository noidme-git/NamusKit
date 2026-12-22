import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSearch

/// How SQLite's and the file store's failures become search errors: whether the index keeps its file (locked, busy),
/// replaces it (unreadable) or reopens it (moved) depends on it.
struct SearchErrorTests {
    /// SQLite's result codes, primary and extended, as the C macros of the extended ones don't reach Swift.
    private enum Code {
        static let error: Int32 = 1
        static let busy: Int32 = 5
        static let interrupt: Int32 = 9
        static let ioError: Int32 = 10
        static let full: Int32 = 13
        static let cantOpen: Int32 = 14
        static let notADatabase: Int32 = 26
        static let ioErrorRead: Int32 = 266
        static let corruptVirtualTable: Int32 = 267
        static let busySnapshot: Int32 = 517
        static let ioErrorWrite: Int32 = 778
        static let readOnlyDatabaseMoved: Int32 = 1032
        static let ioErrorVnode: Int32 = 6922
    }

    @Test(arguments: [
        // Locked: a protected file can't be opened or read while the device is locked; the index keeps it.
        (Code.ioErrorRead, EPERM, SearchError.deviceLocked),
        (Code.cantOpen, EPERM, .deviceLocked),
        (Code.ioError, EPERM, .deviceLocked),
        // Refused for a reason no unlock changes.
        (Code.cantOpen, EACCES, .permissionDenied),
        // Full.
        (Code.full, 0, .outOfSpace),
        (Code.ioErrorWrite, ENOSPC, .outOfSpace),
        // Another process holds the file.
        (Code.busy, 0, .busy),
        (Code.busySnapshot, 0, .busy),
        // Damaged: the index replaces the file.
        (Code.corruptVirtualTable, 0, .unreadableIndex),
        (Code.notADatabase, 0, .unreadableIndex),
        // A cancelled search, stopped by the progress handler.
        (Code.interrupt, 0, .cancelled),
        // Anything else is reported as it is, never as damage.
        (Code.ioErrorRead, 0, .unexpected(domain: "SQLite", code: 266)),
        (Code.cantOpen, ENOENT, .unexpected(domain: "SQLite", code: 14)),
        (Code.error, 0, .unexpected(domain: "SQLite", code: 1))
    ])
    func sqliteCodesSayWhatWentWrong(code: Int32, systemErrorNumber: Int32, expected: SearchError) {
        let failure = SQLiteFailure(code: code, systemErrorNumber: systemErrorNumber)
        let error = SearchError(failure, isProtectedWhileLocked: true)
        #expect(error == expected)
    }

    @Test(arguments: [Code.ioErrorRead, Code.cantOpen, Code.ioError])
    func aRefusalDataProtectionCantExplainIsntALockedDevice(code: Int32) {
        // Such as a file locked against changes, a sandbox, or any refusal on the Mac: no unlock helps.
        let error = SearchError(SQLiteFailure(code: code, systemErrorNumber: EPERM), isProtectedWhileLocked: false)
        #expect(error == .permissionDenied)
    }

    @Test(arguments: [Code.ioErrorVnode, Code.readOnlyDatabaseMoved])
    func aMovedFileIsReportedAsMovedWhateverTheSystemSaid(code: Int32) {
        // A system error number left over from another call must not turn it into "locked".
        let error = SearchError(SQLiteFailure(code: code, systemErrorNumber: EPERM), isProtectedWhileLocked: true)
        #expect(error == .unexpected(domain: "SQLite", code: Int(code)))
        #expect(error.isMovedFile)
    }

    @Test func otherErrorsArentAMovedFile() {
        #expect(!SearchError.unexpected(domain: "SQLite", code: 266).isMovedFile)
        #expect(!SearchError.unexpected(domain: NSPOSIXErrorDomain, code: 6922).isMovedFile)
        #expect(!SearchError.deviceLocked.isMovedFile)
    }

    @Test(arguments: [
        (CoreError.deviceLocked, SearchError.deviceLocked),
        (.permissionDenied, .permissionDenied),
        (.outOfSpace, .outOfSpace),
        (.invalidPath("a/../b"), .invalidPath("a/../b")),
        (.pathConflict("index.sqlite"), .invalidPath("index.sqlite")),
        (.unexpected(domain: NSCocoaErrorDomain, code: 512), .unexpected(domain: NSCocoaErrorDomain, code: 512))
    ])
    func fileStoreErrorsSayWhatWentWrong(error: CoreError, expected: SearchError) {
        #expect(SearchError(fileStoreError: error) == expected)
    }

    @Test(arguments: [CoreError.missingEntitlement, .timedOut])
    func coreErrorsAFileStoreDoesntReportAreUnexpected(error: CoreError) {
        let bridged = error as NSError
        #expect(SearchError(fileStoreError: error) == .unexpected(domain: bridged.domain, code: bridged.code))
    }

    @Test func otherErrorsKeepTheirDomainAndCode() {
        let error = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        #expect(SearchError(fileStoreError: error) == .unexpected(domain: NSPOSIXErrorDomain, code: Int(EACCES)))
    }
}
