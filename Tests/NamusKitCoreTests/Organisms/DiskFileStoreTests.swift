import Foundation
import Testing
@testable import NamusKitCore

/// What only the disk store does; what both stores do is in `FileStoreTests`.
struct DiskFileStoreTests {
    @Test func aPathsURLIsInsideTheDirectory() throws {
        let store = DiskFileStore(directory: URL(filePath: "/tmp/root", directoryHint: .isDirectory))
        #expect(try store.url(for: "a/b.txt").path(percentEncoded: false) == "/tmp/root/a/b.txt")
    }

    @Test func aURLIsNotGivenForAPathThatCouldLeaveTheDirectory() {
        let store = DiskFileStore(directory: URL(filePath: "/tmp/root", directoryHint: .isDirectory))
        #expect(throws: CoreError.invalidPath("../outside")) { try store.url(for: "../outside") }
    }

    @Test func nothingIsCreatedBeforeTheFirstSave() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory)
        _ = try store.url(for: "a.txt")
        #expect(try store.load("a.txt") == nil)
        #expect(try store.contentsOfDirectory(at: "").isEmpty)
        try store.remove("a.txt")
        try store.removeAll()
        #expect(DiskFileStore.kind(of: directory) == .missing)
        try store.save(Data("hello".utf8), to: "a.txt")
        #expect(DiskFileStore.kind(of: directory) == .directory)
    }

    @Test func aSavedFileIsAtItsURL() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory)
        try store.save(Data("hello".utf8), to: "dir/a.txt")
        #expect(try Data(contentsOf: store.url(for: "dir/a.txt")) == Data("hello".utf8))
    }

    /// The file system's own lookup decides, not what the volume says it supports: the iOS simulator looks names up
    /// case-sensitively, as an iPhone does, on a Mac volume that reports case-insensitive names.
    @Test func namesCompareAsTheFileSystemDoes() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory)
        try store.save(Data("upper".utf8), to: "Note.txt")
        let otherCase = directory.appending(path: "note.txt").path(percentEncoded: false)
        let isFoundInOtherCase = FileManager.default.fileExists(atPath: otherCase)
        #expect(try store.load("note.txt") == (isFoundInOtherCase ? Data("upper".utf8) : nil))
    }

    @Test(arguments: [true, false])
    func theDirectoryIsLeftOutOfBackupsWhenAsked(isExcludedFromBackup: Bool) throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory, isExcludedFromBackup: isExcludedFromBackup)
        try store.save(Data("hello".utf8), to: "a.txt")
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == isExcludedFromBackup)
    }

    @Test func hiddenFilesAreNotListedButRemoveAllRemovesThemAndKeepsTheDirectory() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory)
        try store.save(Data("hello".utf8), to: "visible")
        try Data("left over".utf8).write(to: directory.appending(path: ".DS_Store"))
        #expect(try store.contentsOfDirectory(at: "") == ["visible"])
        try store.removeAll()
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).isEmpty)
        #expect(DiskFileStore.kind(of: directory) == .directory)
    }

    @Test func filesSavedWithAProtectionClassReadBack() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory, protection: .completeUntilFirstUserAuthentication)
        try store.save(Data("hello".utf8), to: "dir/a.txt")
        #expect(store.protection == .completeUntilFirstUserAuthentication)
        #expect(try store.load("dir/a.txt") == Data("hello".utf8))
    }

    @Test func creatingAnEmptyFileMakesItWithItsDirectoriesAndProtection() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory, protection: .completeUntilFirstUserAuthentication)

        #expect(try store.createEmptyFile(at: "dir/data.sqlite"))

        #expect(try store.load("dir/data.sqlite") == Data())
        let path = try store.url(for: "dir/data.sqlite").path(percentEncoded: false)
        // Where the system reports a protection class: the Mac doesn't always.
        if let protection = try FileManager.default.attributesOfItem(atPath: path)[.protectionKey] {
            #expect(protection as? FileProtectionType == .completeUntilFirstUserAuthentication)
        }
    }

    @Test func creatingAnEmptyFileLeavesTheOneThatIsThere() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory)
        try store.save(Data("written meanwhile".utf8), to: "dir/data.sqlite")

        #expect(try !store.createEmptyFile(at: "dir/data.sqlite"))

        #expect(try store.load("dir/data.sqlite") == Data("written meanwhile".utf8))
        try store.save(Data(), to: "dir/folder/inside")
        #expect(throws: CoreError.pathConflict("dir/folder")) { try store.createEmptyFile(at: "dir/folder") }
        #expect(throws: CoreError.invalidPath("../outside")) { try store.createEmptyFile(at: "../outside") }
    }

    @Test func protectionClassesBecomeWriteOptions() {
        #expect(DiskFileStore.writingOption(for: .complete) == .completeFileProtection)
        #expect(DiskFileStore.writingOption(for: .completeUnlessOpen) == .completeFileProtectionUnlessOpen)
        #expect(
            DiskFileStore.writingOption(for: .completeUntilFirstUserAuthentication)
                == .completeFileProtectionUntilFirstUserAuthentication
        )
        #expect(DiskFileStore.writingOption(for: .none) == .noFileProtection)
        #expect(DiskFileStore.writingOption(for: FileProtectionType(rawValue: "SomeFutureClass")) == nil)
    }

    @Test func fileSystemFailuresSayWhatWentWrong() {
        let outOfSpace = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteOutOfSpace.rawValue)
        #expect(DiskFileStore.coreError(for: outOfSpace, isProtectedWhileLocked: false) == .outOfSpace)
        let noSpaceLeft = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        #expect(DiskFileStore.coreError(for: noSpaceLeft, isProtectedWhileLocked: false) == .outOfSpace)
        let other = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadCorruptFile.rawValue)
        #expect(
            DiskFileStore.coreError(for: other, isProtectedWhileLocked: true)
                == .unexpected(domain: NSCocoaErrorDomain, code: CocoaError.fileReadCorruptFile.rawValue)
        )
    }

    @Test func aRefusalIsTheLockedDeviceOnlyWhenDataProtectionCanExplainIt() {
        let refused = NSError(
            domain: NSCocoaErrorDomain,
            code: CocoaError.fileReadNoPermission.rawValue,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))]
        )
        #expect(DiskFileStore.coreError(for: refused, isProtectedWhileLocked: true) == .deviceLocked)
        #expect(DiskFileStore.coreError(for: refused, isProtectedWhileLocked: false) == .permissionDenied)
        let notAllowed = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        #expect(DiskFileStore.coreError(for: notAllowed, isProtectedWhileLocked: true) == .permissionDenied)
    }

    /// A file locked against changes, as the Finder's Locked checkbox does: no unlock of the device lets it change.
    @Test func aFileLockedAgainstChangesCannotBeSavedOrRemovedAndSaysSo() throws {
        let directory = temporaryDirectory()
        let store = DiskFileStore(directory: directory)
        try store.save(Data("kept".utf8), to: "note.txt")
        let file = try store.url(for: "note.txt")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file.path(percentEncoded: false))
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file.path(percentEncoded: false))
            try? FileManager.default.removeItem(at: directory)
        }
        #expect(DiskFileStore.isProtectedWhileLocked(file) == false)
        #expect(throws: CoreError.permissionDenied) { try store.save(Data("changed".utf8), to: "note.txt") }
        #expect(throws: CoreError.permissionDenied) { try store.remove("note.txt") }
        #expect(try store.load("note.txt") == Data("kept".utf8))
    }
}
