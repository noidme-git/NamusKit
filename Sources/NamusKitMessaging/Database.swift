import Foundation
import NamusKitCore
import SQLite3

/// A connection to an SQLite database, through the system's SQLite. Not thread-safe: one actor owns it.
final class Database {
    /// A value bound to a statement's parameter.
    enum Value {
        case integer(Int64)
        case text(String)
        case blob(Data)
        case null
    }

    private var handle: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]

    /// Opens the database at `path`, creating it if needed, or a private in-memory database for ":memory:".
    ///
    /// - Parameters:
    ///   - path: The file's path, or ":memory:".
    ///   - protection: The data protection SQLite gives the file and the journal files it keeps beside it, or nil to
    ///     leave them as their directory makes them.
    /// - Throws: ``MessagingError/storageFailed(code:)`` when it can't be opened.
    init(path: String, protection: FileProtectionType? = nil) throws {
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        if let protection {
            flags |= Self.flag(for: protection)
        }
        let result = sqlite3_open_v2(path, &handle, flags, nil)
        guard result == SQLITE_OK else {
            sqlite3_close_v2(handle)
            handle = nil
            throw Self.error(result)
        }
        sqlite3_extended_result_codes(handle, 1)
    }

    deinit {
        for statement in statements.values {
            sqlite3_finalize(statement)
        }
        sqlite3_close_v2(handle)
    }

    /// Runs one or more statements that take no parameters, such as a schema.
    func execute(_ sql: String) throws {
        try check(sqlite3_exec(handle, sql, nil, nil, nil))
    }

    /// Runs a statement with `values` bound to its parameters, in order.
    func run(_ sql: String, _ values: [Value] = []) throws {
        let statement = try prepare(sql, values)
        defer { sqlite3_reset(statement) }
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW {
            result = sqlite3_step(statement)
        }
        try check(result, done: SQLITE_DONE)
    }

    /// Runs a query with `values` bound to its parameters, and reads each row with `read`.
    func query<Row>(_ sql: String, _ values: [Value] = [], _ read: (Cursor) throws -> Row) throws -> [Row] {
        let statement = try prepare(sql, values)
        defer { sqlite3_reset(statement) }
        var rows: [Row] = []
        while true {
            let result = sqlite3_step(statement)
            guard result == SQLITE_ROW else {
                try check(result, done: SQLITE_DONE)
                return rows
            }
            rows.append(try read(Cursor(statement: statement)))
        }
    }

    /// The number in the first column of the query's first row, or nil when there's no row.
    func integer(_ sql: String, _ values: [Value] = []) throws -> Int64? {
        try query(sql, values) { $0.integer(0) }.first
    }

    /// Runs `body` in a transaction: all its changes are kept, or none when it throws.
    func transaction<Result>(_ body: () throws -> Result) throws -> Result {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    /// How many rows the last statement changed.
    var changeCount: Int {
        Int(sqlite3_changes(handle))
    }

    /// A row a query is on.
    struct Cursor {
        fileprivate let statement: OpaquePointer?
        /// The index of the column this cursor calls 0.
        private var offset: Int32 = 0

        fileprivate init(statement: OpaquePointer?) {
            self.statement = statement
        }

        /// A cursor on the same row whose column 0 is `cursor`'s column `offset`: to read a run of columns that
        /// follows others.
        init(_ cursor: Cursor, offset: Int32) {
            statement = cursor.statement
            self.offset = cursor.offset + offset
        }

        /// Whether the column at `index` is null.
        func isNull(_ index: Int32) -> Bool {
            sqlite3_column_type(statement, offset + index) == SQLITE_NULL
        }

        /// The column at `index` as a number.
        func integer(_ index: Int32) -> Int64 {
            sqlite3_column_int64(statement, offset + index)
        }

        /// The column at `index` as text, or nil when it's null.
        func text(_ index: Int32) -> String? {
            guard let bytes = sqlite3_column_text(statement, offset + index) else { return nil }
            let count = Int(sqlite3_column_bytes(statement, offset + index))
            return String(validating: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
        }

        /// The column at `index` as bytes, or nil when it's null.
        func blob(_ index: Int32) -> Data? {
            guard !isNull(index) else { return nil }
            let count = Int(sqlite3_column_bytes(statement, offset + index))
            guard count > 0, let bytes = sqlite3_column_blob(statement, offset + index) else { return Data() }
            return Data(bytes: bytes, count: count)
        }
    }

    // MARK: Internals

    /// The cached statement for `sql`, reset, with `values` bound.
    private func prepare(_ sql: String, _ values: [Value]) throws -> OpaquePointer? {
        let statement: OpaquePointer?
        if let cached = statements[sql] {
            statement = cached
        } else {
            var prepared: OpaquePointer?
            try check(sqlite3_prepare_v3(handle, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &prepared, nil))
            statements[sql] = prepared
            statement = prepared
        }
        sqlite3_reset(statement)
        sqlite3_clear_bindings(statement)
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32 = switch value {
            case .integer(let number):
                sqlite3_bind_int64(statement, index, number)
            case .text(let text):
                sqlite3_bind_text(statement, index, text, -1, Self.transient)
            case .blob(let data):
                data.withUnsafeBytes { bytes in
                    sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(bytes.count), Self.transient)
                }
            case .null:
                sqlite3_bind_null(statement, index)
            }
            try check(result)
        }
        return statement
    }

    /// Throws unless `result` is `done`.
    private func check(_ result: Int32, done: Int32 = SQLITE_OK) throws {
        guard result != done else { return }
        throw Self.error(result)
    }

    /// The error for SQLite's `result`: ``CoreError/outOfSpace`` for a full disk, and
    /// ``MessagingError/storageFailed(code:)`` for the rest.
    private static func error(_ result: Int32) -> any Error {
        if result & 0xFF == SQLITE_FULL { return CoreError.outOfSpace }
        return MessagingError.storageFailed(code: result)
    }

    /// SQLite's open flag for `protection`.
    private static func flag(for protection: FileProtectionType) -> Int32 {
        switch protection {
        case .complete: SQLITE_OPEN_FILEPROTECTION_COMPLETE
        case .completeUnlessOpen: SQLITE_OPEN_FILEPROTECTION_COMPLETEUNLESSOPEN
        case .completeUntilFirstUserAuthentication: SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        case .none: SQLITE_OPEN_FILEPROTECTION_NONE
        default: SQLITE_OPEN_FILEPROTECTION_COMPLETE
        }
    }

    /// Tells SQLite to copy bound text and bytes, as `SQLITE_TRANSIENT` does in C.
    private static var transient: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }
}
