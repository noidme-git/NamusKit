import Foundation
import SQLite3
import Testing
@testable import NamusKitCore

/// The one SQLite connection the kits keep data through: what it binds and reads back, how it waits for another
/// connection's lock, and how its failures reach the kit that opened it.
struct SQLiteDatabaseTests {
    /// An error of the opener's own, to show that failures go through its closure.
    private struct OpenerError: Error, Equatable {
        let failure: SQLiteFailure
    }

    private func memory() throws -> SQLiteDatabase<OpenerError> {
        try SQLiteDatabase(path: ":memory:") { OpenerError(failure: $0) }
    }

    /// Runs `body` with the path of a database file in a new directory, and removes the directory after.
    private func withFile(_ body: (String) throws -> Void) throws {
        let directory = temporaryDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appending(path: "data.sqlite").path(percentEncoded: false))
    }

    @Test func textWithANULCharacterIsKeptWholeAndMatchedWhole() throws {
        let database = try memory()
        try database.execute("CREATE TABLE notes (text TEXT NOT NULL)")

        try database.run("INSERT INTO notes (text) VALUES (?)", [.text("seen\u{0}hidden")])

        #expect(try database.query("SELECT text FROM notes") { $0.text(0) } == ["seen\u{0}hidden"])
        #expect(try database.integer("SELECT count(*) FROM notes WHERE text = ?", [.text("seen")]) == 0)
        #expect(try database.integer("SELECT count(*) FROM notes WHERE text = ?", [.text("seen\u{0}hidden")]) == 1)
    }

    @Test func everyKindOfValueReadsBack() throws {
        let database = try memory()
        try database.execute("CREATE TABLE things (whole INTEGER, fraction REAL, words TEXT, bytes BLOB, missing TEXT)")
        let values: [SQLiteValue] = [.integer(-7), .real(2.5), .text("नमस्ते"), .blob(Data([0, 1, 2])), .null]

        try database.run("INSERT INTO things VALUES (?, ?, ?, ?, ?)", values)

        let rows = try database.query("SELECT whole, fraction, words, bytes, missing FROM things") { row in
            [SQLiteValue.integer(row.integer(0)), .real(row.real(1)), row.text(2).map { .text($0) } ?? .null,
             row.blob(3).map { .blob($0) } ?? .null, row.isNull(4) ? .null : .text(row.text(4) ?? "")]
        }
        #expect(rows == [values])
        #expect(database.lastInsertedRowID == 1)
        #expect(database.changeCount == 1)
    }

    @Test func aRowReadsARunOfColumnsFromWhereItStarts() throws {
        let database = try memory()

        let read = try database.query("SELECT 1, 2, 3") { row in
            let rest = row.columns(from: 1)
            return [rest.integer(0), rest.integer(1), rest.columns(from: 1).integer(0)]
        }

        #expect(read == [[2, 3, 3]])
    }

    @Test func aTransactionKeepsNothingWhenItsBodyThrows() throws {
        let database = try memory()
        try database.execute("CREATE TABLE notes (text TEXT)")
        let undone = OpenerError(failure: SQLiteFailure(code: 0))

        #expect(throws: undone) {
            try database.transaction { () throws(OpenerError) in
                try database.run("INSERT INTO notes (text) VALUES ('gone')")
                throw undone
            }
        }
        try database.transaction { () throws(OpenerError) in
            try database.run("INSERT INTO notes (text) VALUES ('kept')")
        }

        #expect(try database.query("SELECT text FROM notes") { $0.text(0) } == ["kept"])
    }

    @Test func failuresReachTheOpenerAsItsOwnErrors() throws {
        let database = try memory()

        let error = #expect(throws: OpenerError.self) { try database.execute("SELECT * FROM missing") }

        #expect(error?.failure.primaryCode == SQLITE_ERROR)
        try withFile { path in
            let missing = #expect(throws: OpenerError.self) {
                try SQLiteDatabase(path: path, isCreating: false) { OpenerError(failure: $0) }
            }
            #expect(missing?.failure.primaryCode == SQLITE_CANTOPEN)
            #expect(!FileManager.default.fileExists(atPath: path))
        }
    }

    @Test func aConnectionWaitsTwoSecondsForAnotherConnectionsLock() throws {
        try withFile { path in
            let database = try SQLiteDatabase(path: path) { OpenerError(failure: $0) }
            #expect(try database.integer("PRAGMA busy_timeout") == 2_000)
        }
    }

    @Test func aLockHeldLongerThanTheWaitFailsAsBusy() throws {
        try withFile { path in
            let holder = try SQLiteDatabase(path: path) { OpenerError(failure: $0) }
            let waiter = try SQLiteDatabase(path: path, busyTimeout: .milliseconds(1)) { OpenerError(failure: $0) }
            try holder.execute("CREATE TABLE notes (text TEXT)")
            try holder.execute("BEGIN IMMEDIATE")
            defer { try? holder.execute("ROLLBACK") }

            let error = #expect(throws: OpenerError.self) {
                try waiter.run("INSERT INTO notes (text) VALUES ('later')")
            }

            #expect(error?.failure.primaryCode == SQLITE_BUSY)
        }
    }
}
