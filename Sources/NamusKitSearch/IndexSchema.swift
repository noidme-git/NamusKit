import SQLite3

/// How a search index lays out its file, and how it builds the file's tables.
///
/// `documents` keeps each document as it was saved, under a number. `terms` is an FTS5 index of the keys of each
/// document's fields (see ``Tokenizer``), under the same number. It keeps no text of its own (it's contentless), so
/// `indexed_keys` keeps the keys it was given, for taking them out again (see ``TermIndex``). A removal is wiped from
/// every table at once, not left in the file's free space.
enum IndexSchema {
    /// The version of the layout and of how text becomes keys, kept in the file's `user_version`.
    ///
    /// Raise it whenever either changes. An index of any other version is rebuilt from its `documents` when it opens,
    /// so keep the names and meanings of their columns.
    static let version: Int32 = 1

    /// Marks a file as a search index, in its `application_id`, so an index never builds on a database it didn't make.
    static let applicationID: Int32 = 0x6E6B_7378

    /// How much each field's matches count in BM25, in the columns' order: title, body, keywords.
    static let fieldWeights = "4.0, 1.0, 2.0"

    /// An index of another version, rebuilt when it was opened.
    struct Rebuild: Equatable {
        /// The version that wrote it.
        var version: Int32
        /// How many documents were indexed again.
        var documentCount: Int
    }

    /// Readies a database just opened: its settings, and its tables, built for a new database or rebuilt for an index
    /// of another version.
    ///
    /// - Returns: The rebuild, when there was one.
    /// - Throws: ``SearchError/notAnIndex`` for a database this kit didn't make, which it leaves as it is.
    @discardableResult
    static func prepare(_ database: Database) throws(SearchError) -> Rebuild? {
        // Deleted rows are overwritten, and sorting never spills into temporary files outside the protected directory.
        try database.execute("PRAGMA secure_delete = ON; PRAGMA temp_store = MEMORY")
        let found = try header(of: database)
        if found.applicationID == applicationID {
            guard found.version != version else { return nil }
            let documentCount = try build(in: database)
            return Rebuild(version: found.version, documentCount: documentCount)
        }
        guard found.applicationID == 0, found.isEmpty else { throw .notAnIndex }
        try build(in: database)
        return nil
    }

    /// What a file holds, from its header.
    private struct Header {
        /// The file's `application_id`: ``IndexSchema/applicationID`` for an index, 0 for a new database.
        var applicationID: Int32
        /// The file's `user_version`: the version of the index that wrote it.
        var version: Int32
        /// Whether the database has no tables, as a new one hasn't.
        var isEmpty: Bool
    }

    /// The header of the open database.
    private static func header(of database: Database) throws(SearchError) -> Header {
        var found = Header(applicationID: 0, version: 0, isEmpty: true)
        let sql = """
            SELECT (SELECT application_id FROM pragma_application_id), \
            (SELECT user_version FROM pragma_user_version), \
            (SELECT count(*) FROM sqlite_schema)
            """
        try database.run(sql, isCached: false) { row in
            found = Header(
                applicationID: Int32(truncatingIfNeeded: row.integer(0)),
                version: Int32(truncatingIfNeeded: row.integer(1)),
                isEmpty: row.integer(2) == 0
            )
        }
        return found
    }

    /// Creates the tables in a new database, or rebuilds `terms` and `indexed_keys` from the `documents` an index of
    /// another version left, and marks the file as an index of this version, all in one transaction.
    ///
    /// - Returns: How many documents were indexed again.
    /// - Throws: ``SearchError/unreadableIndex`` when `documents` doesn't have the columns this version reads.
    @discardableResult
    static func build(in database: Database) throws(SearchError) -> Int {
        try database.transaction { () throws(SearchError) -> Int in
            do throws(SearchError) {
                try database.execute(createDocuments)
                try database.run(
                    "SELECT number, id, kind, container, date, title, body, keywords FROM documents LIMIT 0",
                    isCached: false
                )
            } catch {
                // A column is missing, for the table or one of its indexes: another version laid it out differently.
                if case .unexpected(SearchError.sqliteDomain, let code) = error, Int32(code) & 0xFF == SQLITE_ERROR {
                    throw SearchError.unreadableIndex
                }
                throw error
            }
            try database.execute(createTerms)
            var count = 0
            let documents = "SELECT number, title, body, keywords FROM documents"
            try database.run(documents, isCached: false) { row throws(SearchError) in
                try TermIndex.save(
                    number: row.integer(0),
                    title: row.text(1),
                    body: row.text(2),
                    keywords: row.text(3),
                    in: database
                )
                count += 1
            }
            try database.execute("PRAGMA application_id = \(applicationID); PRAGMA user_version = \(version)")
            return count
        }
    }

    /// The documents as they were saved. `number` is the document's row in `terms` too; declared, so it never changes.
    /// `date` is in seconds since 2001, as `Date` keeps time, so a date comes back exactly as it was saved.
    private static let createDocuments = """
        CREATE TABLE IF NOT EXISTS documents (
            number INTEGER PRIMARY KEY,
            id TEXT NOT NULL UNIQUE,
            kind TEXT NOT NULL,
            container TEXT,
            date REAL NOT NULL,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            keywords TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS documents_by_kind ON documents (kind, date);
        CREATE INDEX IF NOT EXISTS documents_by_container ON documents (container, date);
        CREATE INDEX IF NOT EXISTS documents_by_date ON documents (date);
        """

    /// The keys of the documents' fields, and what they were. Keys hold no spaces or ASCII punctuation, so the `ascii`
    /// tokenizer splits them exactly where ``Tokenizer`` did, and folds nothing more. `terms` is contentless, without
    /// `contentless_delete`, whose deletes leave the keys in the index until FTS5 merges it: it's told what to take out
    /// (see ``TermIndex``), and `secure-delete` takes it out at once.
    private static let createTerms = """
        DROP TABLE IF EXISTS terms;
        DROP TABLE IF EXISTS indexed_keys;
        CREATE VIRTUAL TABLE terms USING fts5 (title, body, keywords, content = '', tokenize = 'ascii');
        INSERT INTO terms (terms, rank) VALUES ('secure-delete', 1);
        CREATE TABLE indexed_keys (
            number INTEGER PRIMARY KEY,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            keywords TEXT NOT NULL
        );
        """
}
