import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSearch

/// The index's file: when it's made, how it's protected, what a removal leaves in it, and files the index can't use.
struct SearchIndexFileTests {
    /// Runs `body` with a store in a new directory, and removes the directory after.
    private func withStore(
        protection: FileProtectionType? = nil,
        isExcludedFromBackup: Bool = false,
        _ body: (DiskFileStore) async throws -> Void
    ) async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(DiskFileStore(
            directory: directory,
            protection: protection,
            isExcludedFromBackup: isExcludedFromBackup
        ))
    }

    private func fileExists(_ path: String, in store: DiskFileStore) throws -> Bool {
        FileManager.default.fileExists(atPath: try store.url(for: path).path(percentEncoded: false))
    }

    @Test func theFileIsCreatedByTheFirstSaveOnly() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "search/index.sqlite", store: store))
            #expect(try await index.ids(for: "gate").isEmpty)
            #expect(try await index.count() == 0)
            try await index.remove("a")
            try await index.removeAll(matching: .kind(.message))
            try await index.removeAll()
            #expect(try !fileExists("search/index.sqlite", in: store))
            try await index.save(message("a", "the gate"))
            #expect(try fileExists("search/index.sqlite", in: store))
        }
    }

    @Test func documentsAreThereForTheNextIndexOnTheFile() async throws {
        try await withStore { store in
            let storage = SearchIndex.Storage.file(path: "index.sqlite", store: store)
            try await SearchIndex(storage: storage).save(message("a", "the north gate"))
            #expect(try await SearchIndex(storage: storage).ids(for: "gate") == ["a"])
        }
    }

    @Test func theFileHasTheStoresProtectionAndStaysOutOfBackups() async throws {
        try await withStore(protection: .completeUntilFirstUserAuthentication, isExcludedFromBackup: true) { store in
            let index = SearchIndex(storage: .file(path: "search/index.sqlite", store: store))
            try await index.save(message("a", "the gate"))
            #expect(try await index.ids(for: "gate") == ["a"])
            let path = try store.url(for: "search/index.sqlite").path(percentEncoded: false)
            // Where the system reports a protection class: the Mac doesn't always.
            if let protection = try FileManager.default.attributesOfItem(atPath: path)[.protectionKey] {
                #expect(protection as? FileProtectionType == .completeUntilFirstUserAuthentication)
            }
            let values = try store.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(values.isExcludedFromBackup == true)
        }
    }

    @Test func removingEverythingEmptiesTheFileAndKeepsItForTheNextSave() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "index.sqlite", store: store))
            try await index.save(message("a", "zebrafinch nesting season"))
            try await index.removeAll()
            let file = try Data(contentsOf: try store.url(for: "index.sqlite"))
            #expect(file.range(of: Data("zebrafinch".utf8)) == nil)
            #expect(try await index.count() == 0)
            try await index.save(message("b", "the lake"))
            #expect(try await index.ids(for: "the") == ["b"])
        }
    }

    @Test func aDirectoryAtThePathIsRefusedByEveryCall() async throws {
        try await withStore { store in
            try store.save(Data("keep".utf8), to: "index.sqlite/note.txt")
            let index = SearchIndex(storage: .file(path: "index.sqlite", store: store))
            let refusal = SearchError.invalidPath("index.sqlite")
            await #expect(throws: refusal) { try await index.removeAll() }
            await #expect(throws: refusal) { try await index.save(message("a", "the gate")) }
            await #expect(throws: refusal) { try await index.results(for: "gate") }
            await #expect(throws: refusal) { try await index.count() }
            await #expect(throws: refusal) { try await index.remove("a") }
            #expect(try store.load("index.sqlite/note.txt") == Data("keep".utf8))
        }
    }

    @Test func anIndexWhoseFileWasDeletedStartsANewOne() async throws {
        try await withStore { store in
            let sink = InMemoryLogSink()
            let index = SearchIndex(
                storage: .file(path: "search/index.sqlite", store: store),
                log: Log(category: "search", sink: sink, now: { start })
            )
            try await index.save(message("a", "the north gate"))
            // As an app's wipe deletes the store's directory without asking the index.
            try FileManager.default.removeItem(at: store.directory)
            #expect(try await index.ids(for: "gate").isEmpty)
            #expect(try await index.count() == 0)
            try await index.save(message("b", "the south gate"))
            #expect(try await index.ids(for: "gate") == ["b"])
            #expect(sink.entries.map(\.level) == [.notice])
        }
    }

    @Test func anIndexUsesTheFileAnotherIndexPutInItsPlace() async throws {
        try await withStore { store in
            let storage = SearchIndex.Storage.file(path: "index.sqlite", store: store)
            let first = SearchIndex(storage: storage)
            try await first.save(message("a", "the north gate"))
            try FileManager.default.removeItem(at: store.directory)
            // Another process makes a new file at the path.
            try await SearchIndex(storage: storage).save(message("b", "the south gate"))
            #expect(try await first.ids(for: "gate") == ["b"])
            try await first.save(message("c", "the east gate"))
            #expect(try await SearchIndex(storage: storage).count() == 2)
        }
    }

    @Test func aRemovedDocumentsWordsLeaveTheFile() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "index.sqlite", store: store))
            try await index.save([message("kept", "an apple a day"), message("removed", "zebrafinch nesting season")])
            let url = try store.url(for: "index.sqlite")
            #expect(try Data(contentsOf: url).range(of: Data("zebrafinch".utf8)) != nil)
            try await index.remove("removed")
            let file = try Data(contentsOf: url)
            #expect(file.range(of: Data("zebrafinch".utf8)) == nil)
            #expect(file.range(of: Data("nesting".utf8)) == nil)
            #expect(try await index.ids(for: "apple") == ["kept"])
        }
    }

    @Test func anEditedDocumentsOldWordsLeaveTheFile() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "index.sqlite", store: store))
            try await index.save(message("a", "the code is quokkaseven"))
            try await index.save(message("a", "the code is eight"))
            let file = try Data(contentsOf: try store.url(for: "index.sqlite"))
            #expect(file.range(of: Data("quokkaseven".utf8)) == nil)
            #expect(try await index.ids(for: "eight") == ["a"])
            #expect(try await index.ids(for: "quokkaseven").isEmpty)
        }
    }

    @Test func documentsRemovedByAFilterLeaveTheFile() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "index.sqlite", store: store))
            try await index.save([
                message("a", "an apple a day", in: "kept"),
                message("b", "zebrafinch nesting season", in: "cleared")
            ])
            try await index.removeAll(matching: .container("cleared"))
            let file = try Data(contentsOf: try store.url(for: "index.sqlite"))
            #expect(file.range(of: Data("zebrafinch".utf8)) == nil)
            #expect(try await index.ids(for: "apple") == ["a"])
        }
    }

    @Test func theFileSaysItsAnIndexAndWhichVersion() async throws {
        try await withStore { store in
            try await SearchIndex(storage: .file(path: "index.sqlite", store: store)).save(message("a", "the gate"))
            let url = try store.url(for: "index.sqlite")
            #expect(try integers("PRAGMA user_version", onFileAt: url) == [Int64(IndexSchema.version)])
            #expect(try integers("PRAGMA application_id", onFileAt: url) == [Int64(IndexSchema.applicationID)])
        }
    }

    @Test(arguments: [0, IndexSchema.version + 1])
    func aFileFromAnotherVersionIsRebuiltFromItsDocuments(version: Int32) async throws {
        try await withStore { store in
            let storage = SearchIndex.Storage.file(path: "index.sqlite", store: store)
            try await SearchIndex(storage: storage).save([message("a", "the north gate"), message("b", "the lake")])
            let url = try store.url(for: "index.sqlite")
            // As an older or newer version that indexed differently leaves it: other terms, another version number.
            try execute("DROP TABLE terms; PRAGMA user_version = \(version)", onFileAt: url)

            let sink = InMemoryLogSink()
            let index = SearchIndex(storage: storage, log: Log(category: "search", sink: sink, now: { start }))
            #expect(try await index.ids(for: "gate") == ["a"])
            #expect(try await index.count() == 2)
            #expect(try integers("PRAGMA user_version", onFileAt: url) == [Int64(IndexSchema.version)])
            #expect(sink.entries.map(\.level) == [.notice])
            #expect(!sink.entries.contains { $0.message.contains("gate") || $0.message.contains("lake") })
        }
    }

    @Test func anIndexWhoseKeysAnotherSystemMadeIsRebuiltOnce() async throws {
        try await withStore { store in
            let storage = SearchIndex.Storage.file(path: "index.sqlite", store: store)
            try await SearchIndex(storage: storage).save([message("a", "the north gate"), message("b", "the lake")])
            let url = try store.url(for: "index.sqlite")
            // As a system with other Unicode data leaves it: its keys read the sample differently.
            try execute("UPDATE index_info SET value = 'older keys' WHERE name = 'keys'", onFileAt: url)

            let sink = InMemoryLogSink()
            let log = Log(category: "search", sink: sink, now: { start })
            #expect(try await SearchIndex(storage: storage, log: log).ids(for: "gate") == ["a"])
            #expect(try await SearchIndex(storage: storage, log: log).count() == 2)
            #expect(sink.entries.map(\.level) == [.notice])
        }
    }

    @Test func theKeyFingerprintReadsEveryPartOfTheSample() {
        // A sample whose parts all made keys: an update that changes how any of them reads changes the fingerprint.
        #expect(IndexSchema.keyFingerprint.contains("हिंदी"))
        #expect(IndexSchema.keyFingerprint.contains("information"))
        #expect(IndexSchema.keyFingerprint.contains("👍"))
    }

    @Test func anIndexWhoseDocumentsCantBeReadIsReplacedWithAnEmptyOne() async throws {
        try await withStore { store in
            try store.save(Data(), to: "index.sqlite")
            let url = try store.url(for: "index.sqlite")
            // An index of another version, whose documents table has other columns.
            try execute(
                """
                PRAGMA application_id = \(IndexSchema.applicationID);
                CREATE TABLE documents (identifier TEXT, text TEXT);
                INSERT INTO documents VALUES ('a', 'gate');
                PRAGMA user_version = 7
                """,
                onFileAt: url
            )
            let index = SearchIndex(storage: .file(path: "index.sqlite", store: store))
            await #expect(throws: SearchError.unreadableIndex) { try await index.count() }
            #expect(try await index.count() == 0)
            try await index.save(message("a", "the gate"))
            #expect(try await index.ids(for: "gate") == ["a"])
            #expect(try integers("PRAGMA user_version", onFileAt: url) == [Int64(IndexSchema.version)])
        }
    }

    @Test func aDamagedFileIsReplacedWithAnEmptyIndex() async throws {
        try await withStore { store in
            try store.save(Data(repeating: 0x41, count: 4_096), to: "index.sqlite")
            let sink = InMemoryLogSink()
            let index = SearchIndex(
                storage: .file(path: "index.sqlite", store: store),
                log: Log(category: "search", sink: sink, now: { start })
            )
            await #expect(throws: SearchError.unreadableIndex) { try await index.results(for: "gate") }
            #expect(sink.entries.map(\.level) == [.warning])
            #expect(try await index.count() == 0)
            try await index.save(message("a", "the gate"))
            #expect(try await index.ids(for: "gate") == ["a"])
        }
    }

    @Test func aDatabaseTheKitDidntMakeIsLeftAlone() async throws {
        try await withStore { store in
            try store.save(Data(), to: "index.sqlite")
            let url = try store.url(for: "index.sqlite")
            try execute("CREATE TABLE notes (text TEXT); INSERT INTO notes VALUES ('keep me')", onFileAt: url)
            let index = SearchIndex(storage: .file(path: "index.sqlite", store: store))
            await #expect(throws: SearchError.notAnIndex) { try await index.save(message("a", "the gate")) }
            await #expect(throws: SearchError.notAnIndex) { try await index.results(for: "gate") }
            #expect(try integers("SELECT count(*) FROM notes", onFileAt: url) == [1])
            #expect(try integers("SELECT count(*) FROM sqlite_schema WHERE name = 'documents'", onFileAt: url) == [0])
        }
    }

    @Test func aPathThatLeavesTheStoreIsRefused() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "../outside.sqlite", store: store))
            await #expect(throws: SearchError.invalidPath("../outside.sqlite")) {
                try await index.save(message("a", "the gate"))
            }
            await #expect(throws: SearchError.invalidPath("../outside.sqlite")) {
                try await index.results(for: "gate")
            }
        }
    }
}
