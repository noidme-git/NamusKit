import Foundation

// The shared seams every kit codes against. Kits receive these through their initialisers; nothing in NamusKit
// reaches for a global or a singleton. NamusKitCore ships the real implementations and in-memory ones for tests.
// Keep these signatures stable: every other kit is written against them.

/// How important a log entry is.
public enum LogLevel: Int, Sendable, Comparable, CaseIterable {
    case debug, info, notice, warning, error

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One log entry. `message` must never carry secrets or personal data; pass identifiers through `redacted`.
public struct LogEntry: Sendable, Equatable {
    public var level: LogLevel
    public var category: String
    public var message: String
    public var date: Date

    public init(level: LogLevel, category: String, message: String, date: Date) {
        self.level = level
        self.category = category
        self.message = message
        self.date = date
    }
}

/// Where log entries go: the system log, memory for tests, a file, or several of these at once.
public protocol LogSink: Sendable {
    func record(_ entry: LogEntry)
}

/// Small secrets: keys, tokens, passwords. The real one is the keychain; tests use the in-memory one.
public protocol SecretStore: Sendable {
    func data(for key: String) throws -> Data?
    func set(_ data: Data?, for key: String) throws
}

/// Plain settings and small values that aren't secret.
public protocol KeyValueStore: Sendable {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}
