import Foundation

// The shared seams every kit codes against. Kits receive these through their initialisers; nothing in NamusKit
// reaches for a global or a singleton. NamusKitCore ships the real implementations and in-memory ones for tests.
// Keep these signatures stable: every other kit is written against them.

/// How important a log entry is.
public enum LogLevel: Int, Sendable, Comparable, CaseIterable {
    /// Helps while developing: values, branches taken, timings.
    case debug
    /// Helps understand what the app did.
    case info
    /// Something worth noticing that isn't a problem: a setting changed, a fallback used.
    case notice
    /// A problem the app recovered from.
    case warning
    /// A failure: something the person asked for, or the app needed, didn't happen.
    case error

    /// Whether `lhs` is less important than `rhs`.
    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One log entry. `message` must never carry secrets or personal data; pass identifiers through `redacted`.
public struct LogEntry: Sendable, Equatable {
    /// How important the entry is.
    public var level: LogLevel
    /// The part of the app that wrote it, such as "sync".
    public var category: String
    /// What happened, free of secrets and personal data.
    public var message: String
    /// When it was written.
    public var date: Date

    /// Creates an entry.
    public init(level: LogLevel, category: String, message: String, date: Date) {
        self.level = level
        self.category = category
        self.message = message
        self.date = date
    }
}

/// Where log entries go: the system log, memory for tests, a file, or several of these at once.
public protocol LogSink: Sendable {
    /// Takes one entry. Called on the thread that logged it, so it must be quick and must not log itself.
    func record(_ entry: LogEntry)
}

/// Small secrets: keys, tokens, passwords. The real one is the keychain; tests use the in-memory one.
public protocol SecretStore: Sendable {
    /// The secret saved under `key`, or nil when there's none. Throws when the store can't be read now, such as
    /// while the device is locked.
    func data(for key: String) throws -> Data?
    /// Saves `data` under `key`, or removes the key when `data` is nil.
    func set(_ data: Data?, for key: String) throws
}

/// Plain settings and small values that aren't secret.
public protocol KeyValueStore: Sendable {
    /// The data saved under `key`, or nil when there's none.
    func data(for key: String) -> Data?
    /// Saves `data` under `key`, or removes the key when `data` is nil.
    func set(_ data: Data?, for key: String)
}
