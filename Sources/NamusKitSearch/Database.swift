import Foundation
import SQLite3

/// A value for a statement's parameter.
enum SQLiteValue: Sendable {
    case text(String)
    case integer(Int64)
    case real(Double)
    case null
}

/// One row of a statement's results. Valid only inside the closure it's passed to.
struct SQLiteRow {
    fileprivate let statement: OpaquePointer

    /// The text in `column`; empty when it's NULL, or isn't UTF-8 as only a damaged file's could fail to be.
    func text(_ column: Int32) -> String {
        guard let bytes = sqlite3_column_text(statement, column) else { return "" }
        // Read by length, as text may hold NUL characters.
        let count = Int(sqlite3_column_bytes(statement, column))
        return String(validating: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self) ?? ""
    }

    /// The text in `column`, or nil when it's NULL.
    func optionalText(_ column: Int32) -> String? {
        sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : text(column)
    }

    /// The number in `column`.
    func real(_ column: Int32) -> Double {
        sqlite3_column_double(statement, column)
    }

    /// The integer in `column`.
    func integer(_ column: Int32) -> Int64 {
        sqlite3_column_int64(statement, column)
    }
}

/// One connection to a SQLite database, through the system's SQLite.
///
/// It isn't safe to share: the search index's actor is its only user. Closing is releasing it.
final class Database {
    /// How long a statement waits for another process's lock on the file before failing with ``SearchError/busy``.
    private static let busyTimeout: Int32 = 2_000

    /// Tells SQLite to copy bound text, which Swift frees after the call.
    private static var transient: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private let handle: OpaquePointer

    /// Whether data protection can explain the system refusing the database's file: whether a refusal means the device
    /// is locked, or a permission no unlock changes.
    private let isProtectedWhileLocked: Bool

    /// Statements prepared once and kept for reuse, by their SQL.
    private var statements: [String: OpaquePointer] = [:]

    /// Opens the database at `path`, or a new one in memory for ":memory:".
    ///
    /// - Parameters:
    ///   - flags: `sqlite3_open_v2`'s flags.
    ///   - isProtectedWhileLocked: Whether data protection can explain the system refusing the file, so that a refusal
    ///     is reported as ``SearchError/deviceLocked`` rather than ``SearchError/permissionDenied``.
    init(path: String, flags: Int32, isProtectedWhileLocked: Bool) throws(SearchError) {
        var handle: OpaquePointer?
        let code = sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_EXRESCODE, nil)
        guard code == SQLITE_OK, let handle else {
            let error = SearchError(
                sqliteCode: code,
                systemErrorNumber: handle.map { sqlite3_system_errno($0) } ?? 0,
                isProtectedWhileLocked: isProtectedWhileLocked
            )
            sqlite3_close_v2(handle)
            throw error
        }
        self.handle = handle
        self.isProtectedWhileLocked = isProtectedWhileLocked
        sqlite3_busy_timeout(handle, Self.busyTimeout)
    }

    deinit {
        for statement in statements.values {
            sqlite3_finalize(statement)
        }
        sqlite3_close_v2(handle)
    }

    /// The row ID of the row the last insert added.
    var lastInsertedRowID: Int64 {
        sqlite3_last_insert_rowid(handle)
    }

    /// Runs SQL that binds no values and whose rows aren't needed, such as a schema change or a pragma. It may hold
    /// several statements, separated by semicolons.
    func execute(_ sql: String) throws(SearchError) {
        let code = sqlite3_exec(handle, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw error(code) }
    }

    /// Runs one statement with `values` bound to its parameters, in order, and passes each row it returns to `row`.
    ///
    /// - Parameter isCached: Whether to keep the prepared statement for the next call with the same SQL. Pass false for
    ///   SQL made for one call, so the cache stays small.
    func run(
        _ sql: String,
        _ values: [SQLiteValue] = [],
        isCached: Bool = true,
        row: (SQLiteRow) throws(SearchError) -> Void = { _ in }
    ) throws(SearchError) {
        let statement = try prepare(sql, isCached: isCached)
        defer {
            if isCached {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            } else {
                sqlite3_finalize(statement)
            }
        }
        for (offset, value) in values.enumerated() {
            try bind(value, to: Int32(offset + 1), of: statement)
        }
        while true {
            let code = sqlite3_step(statement)
            switch code {
            case SQLITE_ROW:
                try row(SQLiteRow(statement: statement))
            case SQLITE_DONE:
                return
            default:
                throw error(code)
            }
        }
    }

    /// Runs `body`, stopping the statements it runs once the current task is cancelled: they throw
    /// ``SearchError/cancelled``.
    func stoppingWhenCancelled<Value>(_ body: () throws(SearchError) -> Value) throws(SearchError) -> Value {
        // SQLite calls it every 1,000 steps of a statement's program, on the thread running the statement: the task's.
        sqlite3_progress_handler(handle, 1_000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        defer { sqlite3_progress_handler(handle, 0, nil, nil) }
        return try body()
    }

    /// Runs `body` in a transaction that holds the file's write lock from the start: committed when `body` returns,
    /// rolled back when it throws.
    func transaction<Value>(_ body: () throws(SearchError) -> Value) throws(SearchError) -> Value {
        try execute("BEGIN IMMEDIATE")
        do throws(SearchError) {
            let value = try body()
            try execute("COMMIT")
            return value
        } catch {
            // SQLite may have rolled back already, after some failures.
            sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    private func bind(_ value: SQLiteValue, to index: Int32, of statement: OpaquePointer) throws(SearchError) {
        let code = switch value {
        case .text(let text):
            // By length, as text may hold NUL characters; copied, as Swift frees the C string after the call.
            sqlite3_bind_text(statement, index, text, Int32(text.utf8.count), Self.transient)
        case .integer(let number):
            sqlite3_bind_int64(statement, index, number)
        case .real(let number):
            sqlite3_bind_double(statement, index, number)
        case .null:
            sqlite3_bind_null(statement, index)
        }
        guard code == SQLITE_OK else { throw error(code) }
    }

    private func prepare(_ sql: String, isCached: Bool) throws(SearchError) -> OpaquePointer {
        if isCached, let statement = statements[sql] {
            return statement
        }
        var statement: OpaquePointer?
        let code = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard code == SQLITE_OK, let statement else {
            sqlite3_finalize(statement)
            throw error(code)
        }
        if isCached {
            statements[sql] = statement
        }
        return statement
    }

    private func error(_ code: Int32) -> SearchError {
        SearchError(
            sqliteCode: code,
            systemErrorNumber: sqlite3_system_errno(handle),
            isProtectedWhileLocked: isProtectedWhileLocked
        )
    }
}
