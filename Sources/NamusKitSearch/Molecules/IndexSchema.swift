import NamusKitCore
import SQLite3

/// A connection to an index's database, whose failures are search errors.
typealias IndexDatabase = SQLiteDatabase<SearchError>

/// How a search index lays out its file, and how it builds the file's tables.
///
/// `documents` keeps each document as it was saved, under a number. `terms` is an FTS5 index of the keys of each
/// document's fields (see ``Tokenizer``), under the same number. It keeps no text of its own (it's contentless), so
/// `indexed_keys` keeps the keys it was given, for taking them out again (see ``TermIndex``). A removal is wiped from
/// every table at once, not left in the file's free space. `index_info` notes how this system read text into keys
/// (see ``keyFingerprint``).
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

    /// The keys of ``keySample`` as this system reads them, kept in the file to tell when the system's Unicode data
    /// changed.
    ///
    /// Keys depend on the system's Unicode data as well as on this kit: an update can read some text as other keys,
    /// such as a new emoji, which an older system reads as a separator. Documents indexed before it would keep their
    /// old keys and stop matching the same text typed after it, so an index whose fingerprint differs is rebuilt.
    static let keyFingerprint = Tokenizer.keys(in: keySample).joined(separator: " ")

    /// Text whose keys change when the system's Unicode data does in a way that matters to keys: emoji, among them code
    /// points not assigned yet, every Indian script, scripts written without spaces, compatibility forms, folding.
    static let keySample = """
        Café Straße ＨＥＬＬＯ ﬁne ℌ Ǆ İ ς ẞ ǅ 2024 २०२४ ௨௦௨௪ ১২ ੧੨ ૧૨ ୧୨ ౧౨ ೧೨ ൧൨ ١٢ ۱۲ \
        हिन्दी ज़िंदगी चाँद क्\u{200D}षमा সংবাদ ਪੰਜਾਬੀ ગુજરાતી ଓଡ଼ିଆ க\u{0BC6}\u{0BBE}ண்டு నమస్\u{200C}కారం \
        ಕನ್ನಡ മലയാളം සිංහල 中文 日本語 カタカナ ｶﾀｶﾅ ไทย ລາວ ខ្មែរ မြန်မာ 한국어 ᄒᆞᆫ العربية עברית Ελληνικά \
        Русский ქართული infor\u{AD}mation north\u{200B}gate 👍🏽 ❤️ 👨‍👩‍👧 🇮🇳 🏴󠁧󠁢󠁳󠁣󠁴󠁿 1️⃣ 🫨 🙂‍↔️ 🐦‍🔥 🫩 🪾 \
        \u{1FAE9} \u{1FAEA} \u{1FAEB} \u{1FAF9} \u{1FAFA} \u{1FACA} \u{1FACB} \u{1FADC} \u{1FADD} \u{1FA8A} \
        \u{1FA8B} \u{1F6D8} \u{1F6D9} \u{1FA7D} \u{1FAB0} \u{1FAC7} \u{31350} \u{323B0} \u{2EBF0} \u{0897} \u{1E5D0}
        """

    /// Why an index was rebuilt when it was opened.
    enum RebuildCause: Equatable {
        /// Another version of this kit, the one given, wrote it.
        case otherVersion(Int32)
        /// The system read text into other keys when it was written: its Unicode data has changed since.
        case otherKeys
    }

    /// An index rebuilt when it was opened.
    struct Rebuild: Equatable {
        /// Why it was rebuilt.
        var cause: RebuildCause
        /// How many documents were indexed again.
        var documentCount: Int
    }

    /// Readies a database just opened: its settings, and its tables, built for a new database or rebuilt for an index
    /// of another version.
    ///
    /// - Returns: The rebuild, when there was one.
    /// - Throws: ``SearchError/notAnIndex`` for a database this kit didn't make, which it leaves as it is.
    @discardableResult
    static func prepare(_ database: IndexDatabase) throws(SearchError) -> Rebuild? {
        // Deleted rows are overwritten, and sorting never spills into temporary files outside the protected directory.
        try database.execute("PRAGMA secure_delete = ON; PRAGMA temp_store = MEMORY")
        let found = try header(of: database)
        if found.applicationID == applicationID {
            let cause: RebuildCause
            if found.version != version {
                cause = .otherVersion(found.version)
            } else if found.keyFingerprint != keyFingerprint {
                cause = .otherKeys
            } else {
                return nil
            }
            let documentCount = try build(in: database)
            return Rebuild(cause: cause, documentCount: documentCount)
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
        /// The ``keyFingerprint`` of the system that wrote it, or nil when it noted none.
        var keyFingerprint: String?
    }

    /// The header of the open database.
    private static func header(of database: IndexDatabase) throws(SearchError) -> Header {
        var found = Header(applicationID: 0, version: 0, isEmpty: true)
        var hasInfo = false
        let sql = """
            SELECT (SELECT application_id FROM pragma_application_id), \
            (SELECT user_version FROM pragma_user_version), \
            (SELECT count(*) FROM sqlite_schema), \
            (SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'index_info')
            """
        try database.run(sql, isCached: false) { row in
            found = Header(
                applicationID: Int32(truncatingIfNeeded: row.integer(0)),
                version: Int32(truncatingIfNeeded: row.integer(1)),
                isEmpty: row.integer(2) == 0
            )
            hasInfo = row.integer(3) > 0
        }
        guard hasInfo else { return found }
        try database.run("SELECT value FROM index_info WHERE name = 'keys'", isCached: false) { row in
            found.keyFingerprint = row.text(0)
        }
        return found
    }

    /// Creates the tables in a new database, or rebuilds `terms`, `indexed_keys` and `index_info` from the `documents`
    /// an index of another version or system left, and marks the file as an index of this version, all in one
    /// transaction.
    ///
    /// - Returns: How many documents were indexed again.
    /// - Throws: ``SearchError/unreadableIndex`` when `documents` doesn't have the columns this version reads.
    @discardableResult
    static func build(in database: IndexDatabase) throws(SearchError) -> Int {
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
                    title: row.text(1) ?? "",
                    body: row.text(2) ?? "",
                    keywords: row.text(3) ?? "",
                    in: database
                )
                count += 1
            }
            try database.run(
                "INSERT INTO index_info (name, value) VALUES ('keys', ?)",
                [.text(keyFingerprint)],
                isCached: false
            )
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
    /// (see ``TermIndex``), and `secure-delete` takes it out at once. `index_info` notes how the keys were made.
    private static let createTerms = """
        DROP TABLE IF EXISTS terms;
        DROP TABLE IF EXISTS indexed_keys;
        DROP TABLE IF EXISTS index_info;
        CREATE TABLE index_info (name TEXT PRIMARY KEY, value TEXT NOT NULL);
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
