import NamusKitCore

/// The index of the documents' keys: FTS5's `terms`, and `indexed_keys`, which keeps exactly what `terms` was given
/// for each document (see ``IndexSchema``).
///
/// `terms` keeps no text, so it can't find a document's keys by itself: to take a document out, it must be told the
/// keys it was given, and keys it wasn't given would damage it. They come from `indexed_keys`, never from reading the
/// document's text again, as a later system's Unicode tables could read the same text as other keys.
///
/// Every change here writes both tables, in the caller's transaction, so they always agree. With `secure-delete` on,
/// FTS5 takes the keys out of the index at once, and SQLite's `secure_delete` overwrites what both tables freed.
enum TermIndex {
    /// Indexes a document's fields under its number.
    static func save(
        number: Int64,
        title: String,
        body: String,
        keywords: String,
        in database: IndexDatabase
    ) throws(SearchError) {
        let values: [SQLiteValue] = [
            .integer(number),
            .text(indexedForm(of: title)),
            .text(indexedForm(of: body)),
            .text(indexedForm(of: keywords))
        ]
        try database.run("INSERT INTO indexed_keys (number, title, body, keywords) VALUES (?, ?, ?, ?)", values)
        try database.run("INSERT INTO terms (rowid, title, body, keywords) VALUES (?, ?, ?, ?)", values)
    }

    /// Takes a document's keys out of the index. Does nothing when the index holds none under its number.
    static func remove(number: Int64, from database: IndexDatabase) throws(SearchError) {
        // FTS5's 'delete' command, given the keys exactly as they were indexed.
        let delete = "INSERT INTO terms (terms, rowid, title, body, keywords) "
            + "SELECT 'delete', number, title, body, keywords FROM indexed_keys WHERE number = ?"
        try database.run(delete, [.integer(number)])
        try database.run("DELETE FROM indexed_keys WHERE number = ?", [.integer(number)])
    }

    /// Takes every document's keys out of the index.
    static func removeAll(from database: IndexDatabase) throws(SearchError) {
        try database.execute("INSERT INTO terms (terms) VALUES ('delete-all'); DELETE FROM indexed_keys")
    }

    /// A field as `terms` indexes it: its keys, a space apart.
    private static func indexedForm(of text: String) -> String {
        Tokenizer.keys(in: text).joined(separator: " ")
    }
}
