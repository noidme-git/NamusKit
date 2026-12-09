import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSearch

/// Every operation of the search index that writes, reads, decides or fails writes to the log it's given: at the level
/// docs/KITS.md sets, under "search", and never with what a document says, its ID, a query or a path.
///
/// Each test saves documents and searches for words that the messages must not show, and checks that they don't. Only
/// the index logs, so the tests sit with the organisms. Deleting the file in place of emptying it happens only while
/// a device is locked, which a test can't arrange, so that line is left to a device.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log every index is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { start })
    }

    /// Text the messages must never show: the documents' words and IDs, their container, the queries and the paths.
    let personal = ["gate", "north", "lake", "alice", "chat", ".sqlite", ".hidden"]

    @Test func anIndexLogsWhatItSavesFindsCountsAndRemoves() async throws {
        let index = SearchIndex(storage: .inMemory, log: log)
        try await index.save([message("alice-1", "the north gate"), message("alice-2", "the lake")])
        try await index.save([])
        #expect(try await index.ids(for: "gate") == ["alice-1"])
        #expect(try await index.ids(for: "  ").isEmpty)
        #expect(try await index.count() == 2)
        try await index.remove(["alice-1"])
        try await index.removeAll(matching: .kind(.message))
        try await index.removeAll()

        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "search", "Opened the search index"),
            Written(.info, "search", "Saved 2 document(s)"),
            Written(.info, "search", "Found 1 result(s) from offset 0"),
            Written(
                .debug,
                "search",
                "Found nothing without searching: the query, the limit or the filter leaves nothing to find"
            ),
            Written(.debug, "search", "Counted 2 document(s)"),
            Written(.info, "search", "Removed the documents with 1 ID(s)"),
            Written(.info, "search", "Removed the documents a filter covers"),
            Written(.info, "search", "Removed every document")
        ])
        expectNothingPersonal()
    }

    @Test func anIndexLogsItsFileCreatedOpenedAndFoundDeleted() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: "search/index.sqlite", files: store), log: log)
            #expect(try await index.count() == 0)
            try await index.save(message("alice-1", "the north gate"))
            try FileManager.default.removeItem(at: store.directory)
            #expect(try await index.ids(for: "gate").isEmpty)

            #expect(sink.entries.map(Written.init) == [
                Written(.debug, "search", "The search index has no file yet"),
                Written(.debug, "search", "Counted 0 document(s)"),
                Written(.info, "search", "Created a search index file"),
                Written(.debug, "search", "Opened the search index"),
                Written(.info, "search", "Saved 1 document(s)"),
                Written(.notice, "search", "Closed a search index whose file was deleted or replaced"),
                Written(.debug, "search", "The search index has no file yet"),
                Written(.info, "search", "Found 0 result(s) from offset 0")
            ])
            expectNothingPersonal()
        }
    }

    @Test func anIndexLogsAFileItRebuilds() async throws {
        try await withStore { store in
            let storage = SearchIndex.Storage.file(path: "index.sqlite", files: store)
            try await SearchIndex(storage: storage).save([
                message("alice-1", "the north gate"),
                message("alice-2", "the lake")
            ])
            try execute("DROP TABLE terms; PRAGMA user_version = 0", onFileAt: try store.url(for: "index.sqlite"))

            #expect(try await SearchIndex(storage: storage, log: log).ids(for: "gate") == ["alice-1"])

            expectEntry(.notice, "search", "Rebuilt a search index of version 0: 2 documents")
            expectNothingPersonal()
        }
    }

    @Test func anIndexLogsADamagedFileItReplacesAsAWarning() async throws {
        try await withStore { store in
            let damaged = Data(repeating: 0x41, count: 4_096)
            try store.save(damaged, to: "searched.sqlite")
            try store.save(damaged, to: "emptied.sqlite")
            let searched = SearchIndex(storage: .file(path: "searched.sqlite", files: store), log: log)
            await #expect(throws: SearchError.unreadableIndex) { try await searched.results(for: "gate") }
            // Emptying an index whose file was damaged succeeds: the file is replaced with an empty index.
            try await SearchIndex(storage: .file(path: "emptied.sqlite", files: store), log: log).removeAll()

            #expect(sink.entries.map(Written.init).filter { $0.level >= .notice } == [
                Written(.warning, "search", "Replaced an unreadable search index with an empty one"),
                Written(.error, "search", "Couldn't search: SearchError.unreadableIndex"),
                Written(.warning, "search", "Replaced an unreadable search index with an empty one")
            ])
            expectEntry(.info, "search", "Removed every document")
            expectNothingPersonal()
        }
    }

    @Test func aCancelledSearchIsADebugLine() async throws {
        let index = SearchIndex(storage: .inMemory, log: log)
        try await index.save((0..<50).map { message("alice-\($0)", "message \($0) at the gate") })
        let search = Task { () async -> SearchError? in
            withUnsafeCurrentTask { $0?.cancel() }
            do throws(SearchError) {
                _ = try await index.results(for: "gate")
                return nil
            } catch {
                return error
            }
        }
        #expect(await search.value == .cancelled)

        expectEntry(.debug, "search", "A search was cancelled")
        #expect(sink.entries.allSatisfy { $0.level < .warning })
        expectNothingPersonal()
    }

    @Test func everyOperationThatFailsIsAnError() async throws {
        try await withStore { store in
            let index = SearchIndex(storage: .file(path: ".hidden/index.sqlite", files: store), log: log)
            await #expect(throws: SearchError.self) { try await index.save(message("alice-1", "the north gate")) }
            await #expect(throws: SearchError.self) { try await index.remove("alice-1") }
            await #expect(throws: SearchError.self) { try await index.removeAll(matching: .kind(.message)) }
            await #expect(throws: SearchError.self) { try await index.removeAll() }
            await #expect(throws: SearchError.self) { try await index.results(for: "gate") }
            await #expect(throws: SearchError.self) { try await index.count() }

            #expect(sink.entries.map(Written.init) == [
                Written(.error, "search", "Couldn't save 1 document(s): SearchError.invalidPath"),
                Written(.error, "search", "Couldn't remove the documents with 1 ID(s): SearchError.invalidPath"),
                Written(.error, "search", "Couldn't remove the documents a filter covers: SearchError.invalidPath"),
                Written(.error, "search", "Couldn't remove every document: SearchError.invalidPath"),
                Written(.error, "search", "Couldn't search: SearchError.invalidPath"),
                Written(.error, "search", "Couldn't count documents: SearchError.invalidPath")
            ])
            expectNothingPersonal()
        }
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitSearch")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /search(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ category: String, _ message: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.category, entry.message)
        }

        var description: String {
            "\(level) \(category) \(message)"
        }
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under the kit's category, and no message to show what a
    /// document says, its ID or container, a query or a path.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category == "search", "\(entry.category)", sourceLocation: sourceLocation)
            for text in personal {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "SearchIndex": "search"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "HighlightedText": "A value: the words a result matched, built by pure text code.",
        "SearchDocument": "A value whose text is personal: the index logs only how many it saves.",
        "SearchError": "A value: the error this kit throws, which the index logs by its case and safe details.",
        "SearchFilter": "A value: the index logs that it removed what a filter covers, never what the filter names.",
        "SearchQuery": "A value whose text is personal: the index logs only how many results it found.",
        "SearchResult": "A value: the index logs how many it returns."
    ]
}
