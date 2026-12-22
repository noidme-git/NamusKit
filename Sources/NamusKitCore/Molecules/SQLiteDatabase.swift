import Foundation
import SQLite3

/// One connection to an SQLite database, through the system's SQLite: the one way the kits that keep data in SQLite
/// open, read and write it.
///
/// It isn't safe to share: one actor owns it and makes every call. It keeps each statement it prepares for the next
/// call with the same SQL, binds text by its length, so a NUL character in it is kept, and waits a while for another
/// connection's lock on the file, such as an app extension's, before failing with `SQLITE_BUSY`. Every failure goes
/// through the `failure` closure it was opened with, so each kit throws its own errors. Closing is releasing it.
package final class SQLiteDatabase<Failure: Error> {
    /// Tells SQLite to copy bound text and bytes, which Swift frees after the call, as `SQLITE_TRANSIENT` does in C.
    private static var transient: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private let handle: OpaquePointer
    private let failure: (SQLiteFailure) -> Failure
    /// Statements prepared once and kept for reuse, by their SQL.
    private var statements: [String: OpaquePointer] = [:]

    /// Opens the database at `path`, or a new, private one in memory for ":memory:".
    ///
    /// - Parameters:
    ///   - path: The file's path, or ":memory:".
    ///   - isCreating: Whether to create the file when there's none; when false, a missing file fails to open.
    ///   - protection: The data protection SQLite gives the file it creates and the journal files it keeps beside it,
    ///     or nil to leave them as their directory makes them.
    ///   - busyTimeout: How long a statement waits for another connection's lock on the file before it fails; 2
    ///     seconds by default.
    ///   - failure: What each of SQLite's failures means to the kit that opened it.
    /// - Throws: What `failure` makes of SQLite's failure to open it.
    package init(
        path: String,
        isCreating: Bool = true,
        protection: FileProtectionType? = nil,
        busyTimeout: Duration = .seconds(2),
        failure: @escaping (SQLiteFailure) -> Failure
    ) throws(Failure) {
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_EXRESCODE
        if isCreating {
            flags |= SQLITE_OPEN_CREATE
        }
        if let protection {
            flags |= Self.flag(for: protection)
        }
        var opened: OpaquePointer?
        let code = sqlite3_open_v2(path, &opened, flags, nil)
        guard code == SQLITE_OK, let opened else {
            let error = failure(SQLiteFailure(
                code: code,
                systemErrorNumber: opened.map { sqlite3_system_errno($0) } ?? 0
            ))
            sqlite3_close_v2(opened)
            throw error
        }
        handle = opened
        self.failure = failure
        let milliseconds = min(max(busyTimeout / .milliseconds(1), 0), Double(Int32.max))
        sqlite3_busy_timeout(handle, Int32(milliseconds.rounded(.up)))
    }

    deinit {
        for statement in statements.values {
            sqlite3_finalize(statement)
        }
        sqlite3_close_v2(handle)
    }

    /// How many rows the last statement inserted, changed or deleted.
    package var changeCount: Int {
        Int(sqlite3_changes(handle))
    }

    /// The row ID of the row the last insert added.
    package var lastInsertedRowID: Int64 {
        sqlite3_last_insert_rowid(handle)
    }

    /// Runs SQL that binds no values and whose rows aren't needed, such as a schema or a pragma. It may hold several
    /// statements, separated by semicolons.
    package func execute(_ sql: String) throws(Failure) {
        let code = sqlite3_exec(handle, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw error(code) }
    }

    /// Runs one statement with `values` bound to its parameters, in order, and passes each row it returns to `row`.
    ///
    /// - Parameters:
    ///   - isCached: Whether to keep the prepared statement for the next call with the same SQL. Pass false for SQL
    ///     made for one call, so the cache stays small.
    ///   - row: What to do with each row, which is valid only during the call.
    package func run(
        _ sql: String,
        _ values: [SQLiteValue] = [],
        isCached: Bool = true,
        row: (SQLiteRow) throws(Failure) -> Void = { _ in }
    ) throws(Failure) {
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

    /// Runs one query with `values` bound to its parameters, in order, and reads each row it returns with `read`.
    package func query<Row>(
        _ sql: String,
        _ values: [SQLiteValue] = [],
        isCached: Bool = true,
        _ read: (SQLiteRow) throws(Failure) -> Row
    ) throws(Failure) -> [Row] {
        var rows: [Row] = []
        try run(sql, values, isCached: isCached) { (row: SQLiteRow) throws(Failure) in
            rows.append(try read(row))
        }
        return rows
    }

    /// The integer in the first column of the query's first row, or nil when it returns none.
    package func integer(_ sql: String, _ values: [SQLiteValue] = []) throws(Failure) -> Int64? {
        try query(sql, values) { $0.integer(0) }.first
    }

    /// Runs `body` in a transaction that holds the file's write lock from the start: committed when `body` returns,
    /// rolled back when it throws.
    package func transaction<Value>(_ body: () throws(Failure) -> Value) throws(Failure) -> Value {
        try execute("BEGIN IMMEDIATE")
        do throws(Failure) {
            let value = try body()
            try execute("COMMIT")
            return value
        } catch {
            // SQLite may have rolled back already, after some failures.
            sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    /// Runs `body`, stopping the statements it runs once the current task is cancelled: they fail with
    /// `SQLITE_INTERRUPT`.
    package func stoppingWhenCancelled<Value>(_ body: () throws(Failure) -> Value) throws(Failure) -> Value {
        // SQLite calls it every 1,000 steps of a statement's program, on the thread running the statement: the task's.
        sqlite3_progress_handler(handle, 1_000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        defer { sqlite3_progress_handler(handle, 0, nil, nil) }
        return try body()
    }

    // MARK: Internals

    private func prepare(_ sql: String, isCached: Bool) throws(Failure) -> OpaquePointer {
        if isCached, let statement = statements[sql] {
            return statement
        }
        var statement: OpaquePointer?
        let flags = isCached ? UInt32(SQLITE_PREPARE_PERSISTENT) : 0
        let code = sqlite3_prepare_v3(handle, sql, -1, flags, &statement, nil)
        guard code == SQLITE_OK, let statement else {
            sqlite3_finalize(statement)
            throw error(code)
        }
        if isCached {
            statements[sql] = statement
        }
        return statement
    }

    private func bind(_ value: SQLiteValue, to index: Int32, of statement: OpaquePointer) throws(Failure) {
        let code = switch value {
        case .integer(let number):
            sqlite3_bind_int64(statement, index, number)
        case .real(let number):
            sqlite3_bind_double(statement, index, number)
        case .text(let text):
            // By length, as text may hold NUL characters, which a length of -1 would take for its end.
            sqlite3_bind_text(statement, index, text, Int32(text.utf8.count), Self.transient)
        case .blob(let data):
            data.withUnsafeBytes { bytes in
                sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(bytes.count), Self.transient)
            }
        case .null:
            sqlite3_bind_null(statement, index)
        }
        guard code == SQLITE_OK else { throw error(code) }
    }

    private func error(_ code: Int32) -> Failure {
        failure(SQLiteFailure(code: code, systemErrorNumber: sqlite3_system_errno(handle)))
    }

    /// SQLite's open flag for a data protection class; the strictest for a class it doesn't name.
    private static func flag(for protection: FileProtectionType) -> Int32 {
        switch protection {
        case .complete: SQLITE_OPEN_FILEPROTECTION_COMPLETE
        case .completeUnlessOpen: SQLITE_OPEN_FILEPROTECTION_COMPLETEUNLESSOPEN
        case .completeUntilFirstUserAuthentication: SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        case .none: SQLITE_OPEN_FILEPROTECTION_NONE
        default: SQLITE_OPEN_FILEPROTECTION_COMPLETE
        }
    }
}
