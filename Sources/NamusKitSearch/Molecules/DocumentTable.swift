import Foundation
import NamusKitCore

/// The index's documents, row by row: saving, removing, counting and searching them in `documents`, and their keys
/// through ``TermIndex`` (see ``IndexSchema``).
enum DocumentTable {
    /// A document as `documents` holds it.
    private struct Row {
        var number: Int64
        var kind: String
        var container: String?
        var date: Double
        var title: String
        var body: String
        var keywords: String
    }

    /// Adds a document, or replaces the one with its ID: its terms only when its text changed, and nothing when nothing
    /// did.
    static func save(_ document: SearchDocument, in database: IndexDatabase) throws(SearchError) {
        // Keywords are only searched, never shown: one text, a line each, reads as the list does.
        let keywords = document.keywords.joined(separator: "\n")
        let date = document.date.timeIntervalSinceReferenceDate
        let values: [SQLiteValue] = [
            .text(document.kind.rawValue),
            document.container.map(SQLiteValue.text) ?? .null,
            .real(date),
            .text(document.title),
            .text(document.body),
            .text(keywords)
        ]
        guard let stored = try row(withID: document.id, in: database) else {
            try database.run(
                "INSERT INTO documents (kind, container, date, title, body, keywords, id) VALUES (?, ?, ?, ?, ?, ?, ?)",
                values + [.text(document.id)]
            )
            try TermIndex.save(
                number: database.lastInsertedRowID,
                title: document.title,
                body: document.body,
                keywords: keywords,
                in: database
            )
            return
        }
        let isTextChanged = stored.title != document.title || stored.body != document.body
            || stored.keywords != keywords
        let isChanged = isTextChanged || stored.kind != document.kind.rawValue
            || stored.container != document.container || stored.date != date
        guard isChanged else { return }
        if isTextChanged {
            try TermIndex.remove(number: stored.number, from: database)
            try TermIndex.save(
                number: stored.number,
                title: document.title,
                body: document.body,
                keywords: keywords,
                in: database
            )
        }
        try database.run(
            "UPDATE documents SET kind = ?, container = ?, date = ?, title = ?, body = ?, keywords = ? "
                + "WHERE number = ?",
            values + [.integer(stored.number)]
        )
    }

    /// Removes the document with an ID, if there's one.
    static func remove(id: String, from database: IndexDatabase) throws(SearchError) {
        guard let stored = try row(withID: id, in: database) else { return }
        try delete(stored.number, from: database)
    }

    /// Removes the documents a filter covers.
    static func removeAll(matching filter: SearchFilter, from database: IndexDatabase) throws(SearchError) {
        let condition = FilterCondition(filter)
        var numbers: [Int64] = []
        let sql = "SELECT number FROM documents AS d WHERE 1\(condition.sql)"
        try database.run(sql, condition.values, isCached: false) { row in
            numbers.append(row.integer(0))
        }
        for number in numbers {
            try delete(number, from: database)
        }
    }

    /// Removes every document.
    static func removeAll(from database: IndexDatabase) throws(SearchError) {
        try TermIndex.removeAll(from: database)
        try database.execute("DELETE FROM documents")
    }

    /// How many documents a filter covers.
    static func count(matching filter: SearchFilter, in database: IndexDatabase) throws(SearchError) -> Int {
        let condition = FilterCondition(filter)
        var count = 0
        let sql = "SELECT count(*) FROM documents AS d WHERE 1\(condition.sql)"
        try database.run(sql, condition.values, isCached: false) { row in
            count = Int(row.integer(0))
        }
        return count
    }

    /// A page of the documents that match a query.
    ///
    /// - Parameters:
    ///   - query: What to search for, in which documents, and in what order.
    ///   - terms: The query's terms, not empty.
    ///   - limit: The most results to return; more than 0.
    ///   - offset: How many results to skip.
    static func results(
        for query: SearchQuery,
        terms: SearchTerms,
        limit: Int,
        offset: Int,
        in database: IndexDatabase
    ) throws(SearchError) -> [SearchResult] {
        let condition = FilterCondition(query.filter)
        // Nil asks for no snippet, which the excerpt makes of a length of 0.
        let snippetLength = query.snippetLength.map { max(3, $0) } ?? 0
        let order = switch query.order {
        case .relevance: "bm25(terms, \(IndexSchema.fieldWeights)), d.date DESC, d.number DESC"
        case .newestFirst: "d.date DESC, d.number DESC"
        }
        // A body is read only for a snippet.
        let sql = """
            SELECT d.id, d.kind, d.container, d.date, d.title, \(snippetLength > 0 ? "d.body" : "''") \
            FROM terms JOIN documents AS d ON d.number = terms.rowid \
            WHERE terms MATCH ?\(condition.sql) \
            ORDER BY \(order) LIMIT ? OFFSET ?
            """
        let values: [SQLiteValue] = [.text(terms.matchExpression)] + condition.values
            + [.integer(Int64(limit)), .integer(Int64(max(0, offset)))]
        var results: [SearchResult] = []
        try database.run(sql, values, isCached: false) { row throws(SearchError) in
            // Highlighting is most of the work: a stale search, such as one typed over, stops between rows.
            guard !Task.isCancelled else { throw .cancelled }
            results.append(SearchResult(
                id: row.text(0) ?? "",
                kind: SearchDocument.Kind(rawValue: row.text(1) ?? ""),
                container: row.text(2),
                date: Date(timeIntervalSinceReferenceDate: row.real(3)),
                title: HighlightedText(row.text(4) ?? "", highlighting: terms),
                snippet: HighlightedText(excerptOf: row.text(5) ?? "", highlighting: terms, length: snippetLength)
            ))
        }
        return results
    }

    private static func row(withID id: String, in database: IndexDatabase) throws(SearchError) -> Row? {
        var found: Row?
        let sql = "SELECT number, kind, container, date, title, body, keywords FROM documents WHERE id = ?"
        try database.run(sql, [.text(id)]) { row in
            found = Row(
                number: row.integer(0),
                kind: row.text(1) ?? "",
                container: row.text(2),
                date: row.real(3),
                title: row.text(4) ?? "",
                body: row.text(5) ?? "",
                keywords: row.text(6) ?? ""
            )
        }
        return found
    }

    private static func delete(_ number: Int64, from database: IndexDatabase) throws(SearchError) {
        try TermIndex.remove(number: number, from: database)
        try database.run("DELETE FROM documents WHERE number = ?", [.integer(number)])
    }
}
