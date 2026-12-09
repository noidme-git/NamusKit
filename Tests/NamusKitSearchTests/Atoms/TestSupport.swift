import Foundation
import NamusKitCore
import SQLite3
@testable import NamusKitSearch

extension SearchDocument.Kind {
    static let message: Self = "message"
    static let contact: Self = "contact"
    static let note: Self = "note"
}

/// A fixed point in time, so tests never read the clock.
let start = Date(timeIntervalSince1970: 1_800_000_000)

/// `start` moved by some minutes.
func minutes(_ count: Double) -> Date {
    start.addingTimeInterval(count * 60)
}

/// A message: its body and date are what most tests vary.
func message(
    _ id: String,
    _ body: String,
    in container: String? = "chat",
    at date: Date = start,
    title: String = "",
    keywords: [String] = []
) -> SearchDocument {
    SearchDocument(
        id: id,
        kind: .message,
        container: container,
        title: title,
        body: body,
        keywords: keywords,
        date: date
    )
}

extension SearchIndex {
    /// An index in memory holding `documents`.
    static func holding(_ documents: [SearchDocument]) async throws -> SearchIndex {
        let index = SearchIndex(storage: .inMemory)
        try await index.save(documents)
        return index
    }

    /// The IDs of what a query finds, in order.
    func ids(for query: SearchQuery, limit: Int = 100, offset: Int = 0) throws -> [String] {
        try results(for: query, limit: limit, offset: offset).map(\.id)
    }
}

/// A directory no test has used, not created yet.
func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "NamusKitSearchTests-\(UUID().uuidString)", directoryHint: .isDirectory)
}

/// Runs `body` with a store in a new directory, and removes the directory after.
func withStore(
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

/// The keys of `text`, as the index stores them and queries look for them.
func keys(_ text: String) -> [String] {
    Tokenizer.keys(in: text)
}

/// The parts of a highlighted text that are highlighted, as text.
func highlighted(_ text: HighlightedText) -> [String] {
    let characters = Array(text.text)
    return text.highlights.map { String(characters[$0]) }
}

/// What went wrong running SQL on a file directly.
struct SQLiteFailure: Error {
    let code: Int32
}

/// Opens the database file at `url` directly, as another program would, for `body`.
private func withDatabase<Value>(atFile url: URL, _ body: (OpaquePointer?) throws -> Value) throws -> Value {
    var database: OpaquePointer?
    let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
    let opened = sqlite3_open_v2(url.path(percentEncoded: false), &database, flags, nil)
    defer { sqlite3_close_v2(database) }
    guard opened == SQLITE_OK else { throw SQLiteFailure(code: opened) }
    return try body(database)
}

/// Runs SQL, which may hold several statements, on the database file at `url` directly.
func execute(_ sql: String, onFileAt url: URL) throws {
    try withDatabase(atFile: url) { database in
        let code = sqlite3_exec(database, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw SQLiteFailure(code: code) }
    }
}

/// The first column of each row one statement returns, as integers, from the database file at `url` directly.
func integers(_ sql: String, onFileAt url: URL) throws -> [Int64] {
    try withDatabase(atFile: url) { database in
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteFailure(code: sqlite3_errcode(database))
        }
        defer { sqlite3_finalize(statement) }
        var values: [Int64] = []
        var code = sqlite3_step(statement)
        while code == SQLITE_ROW {
            values.append(sqlite3_column_int64(statement, 0))
            code = sqlite3_step(statement)
        }
        guard code == SQLITE_DONE else { throw SQLiteFailure(code: code) }
        return values
    }
}
