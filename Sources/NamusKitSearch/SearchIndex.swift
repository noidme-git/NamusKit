import Foundation
import NamusKitCore

/// An on-device full-text index: an app saves documents, and finds them by the words in them.
///
/// The index keeps its documents in one SQLite file, through the system's SQLite, and searches them with FTS5. It reads
/// documents and queries the same way: words are found by their start, in any order, whatever their case or accents,
/// and in Indian scripts and emoji however the keyboard typed them (see ``SearchQuery``).
///
/// ```swift
/// let index = SearchIndex(storage: .file(path: "search/index.sqlite", store: files))
/// try await index.save(SearchDocument(id: "m1", kind: .message, body: "Meet at the north gate", date: sentAt))
/// let results = try await index.results(for: "nor gat")
/// // results[0].snippet.text is "Meet at the north gate", with "north" and "gate" highlighted.
/// ```
///
/// The index opens its file the first time a call needs it, and creates it with the first save: searching, counting
/// and removing never create one. A file written by another version of this kit is rebuilt from the documents it holds.
/// A damaged one is replaced with an empty one, and the call that found it throws ``SearchError/unreadableIndex``.
///
/// What a removal takes out is wiped from the file, not left in its free space. Use one index per file in a process;
/// the index runs one call at a time.
public actor SearchIndex {
    /// Where an index keeps its documents.
    public enum Storage: Sendable {
        /// In memory, gone when the index is released: for tests and previews.
        case inMemory

        /// In the file at `path` in a store's directory, such as "search/index.sqlite".
        ///
        /// The file and the directories on its way get the store's data protection class and backup setting, and so do
        /// the files SQLite keeps beside it. On iOS, `.completeUntilFirstUserAuthentication` lets an app index while it
        /// runs in the background with the device locked, and `.complete` makes calls throw ``SearchError/locked``
        /// whenever the device is locked. The index owns the file, and the files beside it named after it with
        /// "-journal", "-wal" or "-shm": keep nothing else there.
        case file(path: String, store: DiskFileStore)
    }

    private let file: IndexFile
    private let log: Log?

    /// The open database, once a call needed it.
    private var database: Database?

    /// Creates an index. Nothing is opened or created until a call needs it.
    ///
    /// - Parameters:
    ///   - storage: Where the index keeps its documents.
    ///   - log: Where the index notes rebuilding or replacing its file; nothing is logged without one. It never logs
    ///     what documents say.
    public init(storage: Storage, log: Log? = nil) {
        file = IndexFile(storage: storage)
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
        try withDatabase(creatingFile: true) { database throws(SearchError) in
            try database.transaction { () throws(SearchError) in
                for document in documents {
                    try DocumentTable.save(document, in: database)
                }
            }
        }
    }

    /// Removes the document with an ID. Does nothing when the index holds none.
    public func remove(_ id: String) throws(SearchError) {
        try remove([id])
    }

    /// Removes the documents with these IDs, in one transaction. IDs the index doesn't hold are passed over.
    public func remove(_ ids: [String]) throws(SearchError) {
        guard !ids.isEmpty else { return }
        try withDatabase(creatingFile: false) { database throws(SearchError) in
            try database.transaction { () throws(SearchError) in
                for id in ids {
                    try DocumentTable.remove(id: id, from: database)
                }
            }
        }
    }

    /// Removes the documents a filter covers, such as every document of a kind or in a container, in one transaction.
    ///
    /// Removing every document, the default, deletes the index's file and the files beside it without opening them,
    /// so it works while the device is locked; the next save creates a new file.
    ///
    /// ```swift
    /// try await index.removeAll(matching: .kind(.message))
    /// try await index.removeAll(matching: SearchFilter(dates: .distantPast..<cutoff))
    /// ```
    public func removeAll(matching filter: SearchFilter = .all) throws(SearchError) {
        if filter == .all {
            database = nil
            try file.remove()
            return
        }
        guard !filter.coversNothing else { return }
        try withDatabase(creatingFile: false) { database throws(SearchError) in
            try database.transaction { () throws(SearchError) in
                try DocumentTable.removeAll(matching: filter, from: database)
            }
        }
    }

    // MARK: - Searching

    /// The documents that match a query, a page at a time.
    ///
    /// A query with nothing to search for (see ``SearchQuery/isEmpty``) finds nothing, as does an index with no file
    /// yet.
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
        guard !terms.isEmpty, limit > 0, !query.filter.coversNothing else { return [] }
        let results = try withDatabase(creatingFile: false) { database throws(SearchError) in
            try DocumentTable.results(for: query, terms: terms, limit: limit, offset: offset, in: database)
        }
        return results ?? []
    }

    /// How many documents a filter covers; every document the index holds by default.
    public func count(matching filter: SearchFilter = .all) throws(SearchError) -> Int {
        guard !filter.coversNothing else { return 0 }
        let count = try withDatabase(creatingFile: false) { database throws(SearchError) in
            try DocumentTable.count(matching: filter, in: database)
        }
        return count ?? 0
    }

    // MARK: - Opening

    /// Runs `work` with the open database, opened first if it isn't. Nil when the index has no file yet and
    /// `creatingFile` is false.
    ///
    /// When the file turns out to be damaged, it's replaced with an empty index and ``SearchError/unreadableIndex``
    /// thrown.
    @discardableResult
    private func withDatabase<Value>(
        creatingFile: Bool,
        _ work: (Database) throws(SearchError) -> Value
    ) throws(SearchError) -> Value? {
        do throws(SearchError) {
            guard let database = try openDatabase(creatingFile: creatingFile) else { return nil }
            return try work(database)
        } catch {
            if error == .unreadableIndex {
                try replaceUnreadableFile()
            }
            throw error
        }
    }

    /// The open database, opened first if it isn't. Nil when the index has no file yet and `creatingFile` is false.
    private func openDatabase(creatingFile: Bool) throws(SearchError) -> Database? {
        if let database {
            return database
        }
        if try !file.exists() {
            guard creatingFile else { return nil }
            try file.create()
        }
        let opened = try file.open()
        if let rebuild = try IndexSchema.prepare(opened) {
            log?.notice("Rebuilt a search index of version \(rebuild.version): \(rebuild.documentCount) documents")
        }
        database = opened
        return opened
    }

    /// Replaces an unreadable file with a new, empty index.
    private func replaceUnreadableFile() throws(SearchError) {
        database = nil
        try file.remove()
        try file.create()
        let replacement = try file.open()
        try IndexSchema.prepare(replacement)
        database = replacement
        log?.warning("Replaced an unreadable search index with an empty one")
    }
}
