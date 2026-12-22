import Foundation
import Testing
@testable import NamusKitCore

/// Paths a file store refuses: each could leave the store, or name a hidden file.
let invalidStorePaths = [
    "", "/absolute", "trailing/", "double//slash", ".", "..", "../escape", "a/../b", ".hidden", "a/.hidden",
    "nul\u{0}name"
]

/// Every behaviour of a file store, checked on disk and in memory alike, so the in-memory store can stand in for the
/// disk in other tests.
struct FileStoreTests {
    let hello = Data("hello".utf8)

    @Test(arguments: FileStoreKind.allCases)
    func savesAndLoadsAFile(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "note.txt")
            #expect(try store.load("note.txt") == hello)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func savingAgainReplacesTheContents(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "note.txt")
            try store.save(Data("bye".utf8), to: "note.txt")
            #expect(try store.load("note.txt") == Data("bye".utf8))
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func anEmptyFileIsAFile(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(Data(), to: "empty")
            #expect(try store.load("empty") == Data())
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func loadingAMissingFileGivesNil(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            #expect(try store.load("missing.txt") == nil)
            #expect(try store.load("missing/inside.txt") == nil)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func savingCreatesTheDirectoriesOnTheWay(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "a/b/c.txt")
            #expect(try store.contentsOfDirectory(at: "") == ["a"])
            #expect(try store.contentsOfDirectory(at: "a") == ["b"])
            #expect(try store.contentsOfDirectory(at: "a/b") == ["c.txt"])
            #expect(try store.load("a/b/c.txt") == hello)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func contentsAreTheSortedNamesDirectlyInside(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            for path in ["b.txt", "a.txt", "dir/x.txt", "dir/sub/y.txt"] {
                try store.save(hello, to: path)
            }
            #expect(try store.contentsOfDirectory(at: "") == ["a.txt", "b.txt", "dir"])
            #expect(try store.contentsOfDirectory(at: "dir") == ["sub", "x.txt"])
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func contentsOfAMissingDirectoryAreEmpty(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            #expect(try store.contentsOfDirectory(at: "").isEmpty)
            #expect(try store.contentsOfDirectory(at: "missing").isEmpty)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func removingAFileLeavesTheOthers(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "dir/one")
            try store.save(hello, to: "dir/two")
            try store.remove("dir/one")
            #expect(try store.load("dir/one") == nil)
            #expect(try store.contentsOfDirectory(at: "dir") == ["two"])
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func removingADirectoryRemovesEverythingInIt(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            for path in ["dir/one", "dir/sub/two", "dirt", "other"] {
                try store.save(hello, to: path)
            }
            try store.remove("dir")
            #expect(try store.load("dir/one") == nil)
            #expect(try store.load("dir/sub/two") == nil)
            #expect(try store.contentsOfDirectory(at: "") == ["dirt", "other"])
        }
    }

    /// A directory stays when its last file goes, until it's removed itself: listed in its parent, in the way of a
    /// file with its path.
    @Test(arguments: FileStoreKind.allCases)
    func aDirectoryStaysWhenItsLastFileIsRemoved(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "chats/42/m1")
            try store.remove("chats/42/m1")

            #expect(try store.contentsOfDirectory(at: "chats") == ["42"])
            #expect(try store.contentsOfDirectory(at: "chats/42").isEmpty)
            #expect(throws: CoreError.pathConflict("chats/42")) { try store.load("chats/42") }
            #expect(throws: CoreError.pathConflict("chats/42")) { try store.save(hello, to: "chats/42") }

            try store.remove("chats/42")
            #expect(try store.contentsOfDirectory(at: "") == ["chats"])
            #expect(try store.contentsOfDirectory(at: "chats").isEmpty)
            try store.save(hello, to: "chats/42")
            #expect(try store.load("chats/42") == hello)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func removingSomethingThatIsNotThereSucceeds(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.remove("missing")
            try store.save(hello, to: "file")
            try store.remove("file/inside")
            #expect(try store.load("file") == hello)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func removeAllEmptiesTheStoreAndItCanBeUsedAgain(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "a/b")
            try store.save(hello, to: "c")
            try store.removeAll()
            #expect(try store.contentsOfDirectory(at: "").isEmpty)
            #expect(try store.load("c") == nil)
            try store.save(hello, to: "a/b")
            #expect(try store.load("a/b") == hello)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func removeAllOnAnEmptyStoreSucceeds(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.removeAll()
            #expect(try store.contentsOfDirectory(at: "").isEmpty)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func namesKeepTheirUnicode(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "café/naïve ✓.txt")
            #expect(try store.contentsOfDirectory(at: "") == ["café"])
            #expect(try store.contentsOfDirectory(at: "café") == ["naïve ✓.txt"])
            #expect(try store.load("café/naïve ✓.txt") == hello)
        }
    }

    // MARK: Paths that are refused

    @Test(arguments: FileStoreKind.allCases, invalidStorePaths)
    func pathsThatCouldLeaveTheStoreOrHideAFileAreRefused(kind: FileStoreKind, path: String) throws {
        try withFileStore(kind) { store throws in
            #expect(throws: CoreError.invalidPath(path)) { try store.load(path) }
            #expect(throws: CoreError.invalidPath(path)) { try store.save(hello, to: path) }
            #expect(throws: CoreError.invalidPath(path)) { try store.remove(path) }
            if !path.isEmpty {
                #expect(throws: CoreError.invalidPath(path)) { try store.contentsOfDirectory(at: path) }
            }
        }
    }

    // MARK: Files and directories in each other's way

    @Test(arguments: FileStoreKind.allCases)
    func aFileCannotBeSavedWhereADirectoryIs(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "a/b")
            #expect(throws: CoreError.pathConflict("a")) { try store.save(hello, to: "a") }
            #expect(try store.load("a/b") == hello)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func aFileCannotBeSavedInsideAFile(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "a")
            #expect(throws: CoreError.pathConflict("a/b/c")) { try store.save(hello, to: "a/b/c") }
            #expect(try store.load("a") == hello)
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func loadingADirectoryIsAConflict(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "a/b")
            #expect(throws: CoreError.pathConflict("a")) { try store.load("a") }
        }
    }

    @Test(arguments: FileStoreKind.allCases)
    func listingAFileIsAConflict(kind: FileStoreKind) throws {
        try withFileStore(kind) { store throws in
            try store.save(hello, to: "a")
            #expect(throws: CoreError.pathConflict("a")) { try store.contentsOfDirectory(at: "a") }
        }
    }
}

/// What only the in-memory store does; what both stores do is in `FileStoreTests`.
struct InMemoryFileStoreTests {
    @Test func namesCompareExactlyLetterCaseIncluded() throws {
        let store = InMemoryFileStore()
        try store.save(Data("upper".utf8), to: "Note.txt")
        try store.save(Data("lower".utf8), to: "note.txt")
        #expect(try store.contentsOfDirectory(at: "") == ["Note.txt", "note.txt"])
        #expect(try store.load("Note.txt") == Data("upper".utf8))
    }
}
