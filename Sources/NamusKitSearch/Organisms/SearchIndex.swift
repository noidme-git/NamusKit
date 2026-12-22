import Foundation
import NamusKitCore

/// An on-device full-text index: an app saves documents, and finds them by the words in them.
///
/// The index keeps its documents in one SQLite file, through the system's SQLite, and searches them with FTS5. It reads
/// documents and queries the same way: words are found by their start, in any order, whatever their case or accents,
/// and in Indian scripts and emoji however the keyboard typed them (see ``SearchQuery``).
///
/// ```swift
/// let index = SearchIndex(storage: .file(path: "search/index.sqlite", files: files))
/// try await index.save(SearchDocument(id: "m1", kind: .message, body: "Meet at the north gate", date: sentAt))
/// let results = try await index.results(for: "nor gat")
/// // results[0].snippet.text is "Meet at the north gate", with "north" and "gate" highlighted.
/// ```
///
/// The index opens its file the first time a call needs it, and creates it with the first save: searching, counting
/// and removing never create one. A file written by another version of this kit is rebuilt from the documents it holds.
/// A damaged one is replaced with an empty one, and the call that found it throws ``SearchError/unreadableIndex``.
///
/// What a removal takes out, and what a save replaces, is wiped from the file, not left in its free space.
///
/// An app and its extensions may each keep an index on the same file, such as one in an app group's container:
/// SQLite's locks keep their writes apart, and a call waits a while for another process's write before it throws
/// ``SearchError/busy``. When the file is deleted or replaced under an index, by another process or by an app deleting
/// its directory, the index's next call uses the file that's there, or finds none. In one process, use one index per
/// file.
///
/// The index runs one call at a time, on a queue of its own: SQLite's calls block while they wait for the disk or for
/// another process, and they never hold up the threads Swift's tasks share.
public actor SearchIndex {
    /// Where an index keeps its documents.
    public enum Storage: Sendable {
        /// In memory, gone when the index is released: for tests and previews.
        case inMemory

        /// In the file at `path` in the directory of a store of files, such as "search/index.sqlite".
        ///
        /// The file and the directories on its way get the store's data protection class and backup setting, and so do
        /// the files SQLite keeps beside it. On iOS, `.completeUntilFirstUserAuthentication` lets an app index while it
        /// runs in the background with the device locked, and `.complete` makes calls throw
        /// ``SearchError/deviceLocked`` whenever the device is locked. The index owns the file, and the files beside it
        /// named after it with "-journal", "-wal" or "-shm": keep nothing else there.
        case file(path: String, files: DiskFileStore)
    }

    /// An open database, and the file it was opened from.
    private struct Connection {
        let database: IndexDatabase
        /// The file it was opened from, or nil when that was gone by the time it was open.
        let file: FileIdentity?
    }

    private let file: IndexFile
    private let log: Log

    /// The queue the index's calls run on.
    private let queue = DispatchSerialQueue(label: "search index")

    /// Runs the index's calls on its own serial queue, off the threads Swift's tasks share.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    /// The open database, once a call needed it.
    private var connection: Connection?

    /// Creates an index. Nothing is opened or created until a call needs it.
    ///
    /// - Parameters:
    ///   - storage: Where the index keeps its documents.
    ///   - log: Where the index notes what it does, under the category "search": documents saved and removed,
    ///     searches and counts, its file created, opened, rebuilt, replaced or found deleted, and every failure;
    ///     nothing by default. It never logs what documents say, their IDs, a query or a path.
    public init(storage: Storage, log: Log = .disabled) {
        file = IndexFile(storage: storage)
        var log = log
        log.category = "search"
        self.log = log
    }

    // MARK: - Saving and removing

    /// Saves a document, replacing the one with its ID if the index holds one.
    ///
    /// Saving a document exactly as the index holds it changes nothing in the file.
    public func save(_ document: SearchDocument) throws(SearchError) {
        try save([document])
    }

    /// Saves documents in one transaction, each replacing the one with its ID if the index holds one: all are saved or,
    /// when this throws, none.
    ///
    /// Of documents with the same ID, the last is kept.
    public func save(_ documents: [SearchDocument]) throws(SearchError) {
        guard !documents.isEmpty else { return }
        do throws(SearchError) {
            try withDatabase(creatingFile: true) { database throws(SearchError) in
                try database.transaction { () throws(SearchError) in
                    for document in documents {
                        try DocumentTable.save(document, in: database)
                    }
                }
            }
        } catch {
            log.error("Couldn't save \(documents.count) document(s): \(error)")
            throw error
        }
        log.info("Saved \(documents.count) document(s)")
    }

    /// Removes the document with an ID. Does nothing when the index holds none.
    public func remove(_ id: String) throws(SearchError) {
        try remove([id])
    }

    /// Removes the documents with these IDs, in one transaction. IDs the index doesn't hold are passed over.
    public func remove(_ ids: [String]) throws(SearchError) {
        guard !ids.isEmpty else { return }
        do throws(SearchError) {
            try withDatabase(creatingFile: false) { database throws(SearchError) in
                try database.transaction { () throws(SearchError) in
                    for id in ids {
                        try DocumentTable.remove(id: id, from: database)
                    }
                }
            }
        } catch {
            log.error("Couldn't remove the documents with \(ids.count) ID(s): \(error)")
            throw error
        }
        log.info("Removed the documents with \(ids.count) ID(s)")
    }

    /// Removes the documents a filter covers, such as every document of a kind or in a container, in one transaction.
    ///
    /// Removing every document, the default, empties the index. While the device is locked and the file can't be
    /// opened, it deletes the file and the files beside it instead, which the system allows, and the next save creates
    /// a new one.
    ///
    /// ```swift
    /// try await index.removeAll(matching: .kind(.message))
    /// try await index.removeAll(matching: SearchFilter(dates: .distantPast..<cutoff))
    /// ```
    public func removeAll(matching filter: SearchFilter = .all) throws(SearchError) {
        guard !filter.coversNothing else { return }
        guard filter == .all else {
            do throws(SearchError) {
                try withDatabase(creatingFile: false) { database throws(SearchError) in
                    try database.transaction { () throws(SearchError) in
                        try DocumentTable.removeAll(matching: filter, from: database)
                    }
                }
            } catch {
                log.error("Couldn't remove the documents a filter covers: \(error)")
                throw error
            }
            log.info("Removed the documents a filter covers")
            return
        }
        do throws(SearchError) {
            try withDatabase(creatingFile: false) { database throws(SearchError) in
                try database.transaction { () throws(SearchError) in
                    try DocumentTable.removeAll(from: database)
                }
            }
        } catch {
            switch error {
            case .deviceLocked:
                // Emptied through SQLite, the file stays usable by other processes that have it open. Locked, none can
                // read or write it, and the system still lets it be deleted.
                log.notice("Deleting the search index's file in place of emptying it: the device is locked")
                connection = nil
                do throws(SearchError) {
                    try file.remove()
                } catch {
                    log.error("Couldn't delete the search index's file: \(error)")
                    throw error
                }
            case .unreadableIndex:
                // It's been replaced with an empty index already.
                break
            default:
                log.error("Couldn't remove every document: \(error)")
                throw error
            }
        }
        log.info("Removed every document")
    }

    /// Adds the index's step to the app's data wipe: it removes every document, as ``removeAll(matching:)`` does,
    /// while the device is locked too.
    ///
    /// The step's ID is "search:" followed by the index's path, so indexes on different files each have one.
    ///
    /// ```swift
    /// var registry = Registry()
    /// index.register(into: &registry)
    /// ```
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step(wipeStepID) { try await self.removeAll() })
    }

    /// The ID of the index's step in a data wipe.
    private nonisolated var wipeStepID: String {
        switch file.storage {
        case .file(let path, _): "search:\(path)"
        case .inMemory: "search:in-memory:\(UInt(bitPattern: ObjectIdentifier(self).hashValue))"
        }
    }

    // MARK: - Searching

    /// The documents that match a query, a page at a time.
    ///
    /// A query with nothing to search for (see ``SearchQuery/isEmpty``) finds nothing, as does an index with no file
    /// yet. When the task that asked is cancelled, as search-as-you-type cancels the search for what was typed before,
    /// the search stops and throws ``SearchError/cancelled``.
    ///
    /// - Parameters:
    ///   - query: What to search for, in which documents, and in what order.
    ///   - limit: The most results to return; 20 by default. 0 or less returns none.
    ///   - offset: How many results to skip, for the pages after the first.
    public func results(
        for query: SearchQuery,
        limit: Int = 20,
        offset: Int = 0
    ) throws(SearchError) -> [SearchResult] {
        let terms = SearchTerms(parsing: query.text)
        guard !terms.isEmpty, limit > 0, !query.filter.coversNothing else {
            log.debug("Found nothing without searching: the query, the limit or the filter leaves nothing to find")
            return []
        }
        let results: [SearchResult]?
        do throws(SearchError) {
            results = try withDatabase(creatingFile: false) { database throws(SearchError) in
                try database.stoppingWhenCancelled { () throws(SearchError) in
                    try DocumentTable.results(for: query, terms: terms, limit: limit, offset: offset, in: database)
                }
            }
        } catch .cancelled {
            log.debug("A search was cancelled")
            throw .cancelled
        } catch {
            log.error("Couldn't search: \(error)")
            throw error
        }
        log.info("Found \(results?.count ?? 0) result(s) from offset \(offset)")
        return results ?? []
    }

    /// How many documents a filter covers; every document the index holds by default.
    public func count(matching filter: SearchFilter = .all) throws(SearchError) -> Int {
        guard !filter.coversNothing else { return 0 }
        let count: Int?
        do throws(SearchError) {
            count = try withDatabase(creatingFile: false) { database throws(SearchError) in
                try DocumentTable.count(matching: filter, in: database)
            }
        } catch {
            log.error("Couldn't count documents: \(error)")
            throw error
        }
        log.debug("Counted \(count ?? 0) document(s)")
        return count ?? 0
    }

    // MARK: - Opening

    /// Runs `work` with the database in the index's file, opened first if it isn't. Nil when the index has no file and
    /// `creatingFile` is false.
    ///
    /// When SQLite finds the file deleted or replaced while `work` runs, `work` runs once more, with the file that's
    /// there then. When the file turns out to be damaged, it's replaced with an empty index and
    /// ``SearchError/unreadableIndex`` thrown.
    @discardableResult
    private func withDatabase<Value>(
        creatingFile: Bool,
        _ work: (IndexDatabase) throws(SearchError) -> Value
    ) throws(SearchError) -> Value? {
        do throws(SearchError) {
            do throws(SearchError) {
                return try run(work, creatingFile: creatingFile)
            } catch let error where error.isMovedFile {
                closeMovedFile()
                return try run(work, creatingFile: creatingFile)
            }
        } catch {
            if error == .unreadableIndex {
                try replaceUnreadableFile()
            }
            throw error
        }
    }

    /// Runs `work` with the database in the index's file. Nil when the index has no file and `creatingFile` is false.
    private func run<Value>(
        _ work: (IndexDatabase) throws(SearchError) -> Value,
        creatingFile: Bool
    ) throws(SearchError) -> Value? {
        guard let database = try openDatabase(creatingFile: creatingFile) else { return nil }
        return try work(database)
    }

    /// The database in the index's file, opened first if it isn't, or if the file it was opened from was deleted or
    /// replaced since. Nil when the index has no file and `creatingFile` is false.
    private func openDatabase(creatingFile: Bool) throws(SearchError) -> IndexDatabase? {
        let current = try file.identity()
        if let connection {
            if let current, connection.file == current {
                return connection.database
            }
            closeMovedFile()
        }
        if current == nil {
            guard creatingFile else {
                log.debug("The search index has no file yet")
                return nil
            }
            try file.create()
            log.info("Created a search index file")
        }
        let opened = try file.open()
        if let rebuild = try IndexSchema.prepare(opened) {
            switch rebuild.cause {
            case .otherVersion(let version):
                log.notice("Rebuilt a search index of version \(version): \(rebuild.documentCount) documents")
            case .otherKeys:
                log.notice("Rebuilt a search index after a system update: \(rebuild.documentCount) documents")
            }
        }
        connection = Connection(database: opened, file: try file.identity())
        log.debug("Opened the search index")
        return opened
    }

    /// Closes the open database, whose file was deleted or replaced: it isn't the index's any more, and reading it
    /// would find what was deleted with it.
    private func closeMovedFile() {
        connection = nil
        log.notice("Closed a search index whose file was deleted or replaced")
    }

    /// Replaces an unreadable file with a new, empty index.
    private func replaceUnreadableFile() throws(SearchError) {
        connection = nil
        try file.remove()
        try file.create()
        let replacement = try file.open()
        try IndexSchema.prepare(replacement)
        connection = Connection(database: replacement, file: try file.identity())
        log.warning("Replaced an unreadable search index with an empty one")
    }
}
