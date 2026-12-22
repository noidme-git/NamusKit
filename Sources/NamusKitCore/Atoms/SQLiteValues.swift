import Foundation
import SQLite3

/// A value bound to a parameter of an ``SQLiteDatabase`` statement.
package enum SQLiteValue: Sendable, Equatable {
    /// A whole number.
    case integer(Int64)
    /// A floating-point number.
    case real(Double)
    /// Text, bound by its length in UTF-8, so a NUL character in it is kept, not taken for its end.
    case text(String)
    /// Bytes.
    case blob(Data)
    /// No value.
    case null
}

/// A failure the system's SQLite reported, for the kit that opened the database to say what it means.
package struct SQLiteFailure: Error, Sendable, Equatable {
    /// SQLite's extended result code.
    package let code: Int32

    /// The system's error number when the failure came from the file system, as SQLite last saw it; 0 when it saw
    /// none. Left over from another call unless ``code`` is an I/O, open, permission or authorisation failure.
    package let systemErrorNumber: Int32

    /// SQLite's primary result code: the low byte of the extended one, such as `SQLITE_BUSY` for every kind of busy.
    package var primaryCode: Int32 {
        code & 0xFF
    }

    /// A failure with SQLite's extended result `code` and the system's error number.
    package init(code: Int32, systemErrorNumber: Int32 = 0) {
        self.code = code
        self.systemErrorNumber = systemErrorNumber
    }
}

/// The row a statement of an ``SQLiteDatabase`` is on. Valid only inside the closure it's passed to.
package struct SQLiteRow {
    private let statement: OpaquePointer
    /// The statement's column this row calls 0.
    private let first: Int32

    init(statement: OpaquePointer) {
        self.statement = statement
        first = 0
    }

    private init(statement: OpaquePointer, first: Int32) {
        self.statement = statement
        self.first = first
    }

    /// The same row with `column` as its column 0: to read a run of columns that follows others.
    package func columns(from column: Int32) -> SQLiteRow {
        SQLiteRow(statement: statement, first: first + column)
    }

    /// Whether the value in `column` is NULL.
    package func isNull(_ column: Int32) -> Bool {
        sqlite3_column_type(statement, first + column) == SQLITE_NULL
    }

    /// The integer in `column`; 0 for NULL.
    package func integer(_ column: Int32) -> Int64 {
        sqlite3_column_int64(statement, first + column)
    }

    /// The number in `column`; 0 for NULL.
    package func real(_ column: Int32) -> Double {
        sqlite3_column_double(statement, first + column)
    }

    /// The text in `column`, read by its length, so a NUL character in it is kept; nil for NULL, or for text that
    /// isn't UTF-8, as only a damaged file's could fail to be.
    package func text(_ column: Int32) -> String? {
        guard let bytes = sqlite3_column_text(statement, first + column) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, first + column))
        return String(validating: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
    }

    /// The bytes in `column`; nil for NULL.
    package func blob(_ column: Int32) -> Data? {
        guard !isNull(column) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, first + column))
        guard count > 0, let bytes = sqlite3_column_blob(statement, first + column) else { return Data() }
        return Data(bytes: bytes, count: count)
    }
}
