import Foundation

/// Writes log entries under one category to a sink, skipping those below a minimum level.
///
/// A log is a small value: copy it, set its ``category`` for a part of the code, and pass it on. A message is built
/// only when its level reaches ``minimumLevel``, so a debug line costs nothing while debug logging is off.
///
/// ```swift
/// let log = Log(category: "sync", sink: SystemLogSink(subsystem: "com.example.app"), redactor: redactor)
/// log.info("Synced \(count) items for \(redacted: accountID)")
/// ```
///
/// A message interpolates only what can't carry secrets or personal data: numbers, Booleans, durations, levels, and
/// errors, which are written without their descriptions. Identifiers go through `redacted:`, which writes a short
/// salted hash, and other text through `public:` once it's checked to be safe; anything else doesn't compile (see
/// ``LogMessage``).
///
/// Code that logs, a kit's types included, takes a log in its initialiser, with ``disabled`` as the default, and
/// writes under a category of its own on a copy. It never takes a ``LogSink``: the log is what redacts identifiers,
/// summarises errors, skips levels below the minimum and dates entries by the app's clock.
///
/// ```swift
/// public init(session: URLSession, log: Log = .disabled) {
///     var log = log
///     log.category = "api"
///     self.log = log
/// }
/// ```
public struct Log: Sendable {
    /// A log that writes nothing and never builds its messages: the default for code that's given no log.
    ///
    /// A copy with another category or minimum level writes nothing either.
    public static let disabled = Log()

    /// The category every entry from this log carries, such as "sync" or "storage".
    public var category: String
    /// The lowest level this log writes. Entries below it are dropped before their message is built.
    public var minimumLevel: LogLevel

    /// Where entries go; nil for a log that writes nothing.
    private let sink: (any LogSink)?
    private let redactor: Redactor?
    private let now: @Sendable () -> Date

    /// Creates a log.
    ///
    /// - Parameters:
    ///   - category: The category every entry carries, such as "sync".
    ///   - sink: Where entries go.
    ///   - minimumLevel: The lowest level written; info by default.
    ///   - redactor: Hashes the identifiers interpolated with `redacted:`. Without one, they're written as
    ///     `<redacted>`, so nothing can follow them from line to line.
    ///   - now: The clock that dates each entry.
    public init(
        category: String,
        sink: any LogSink,
        minimumLevel: LogLevel = .info,
        redactor: Redactor? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.category = category
        self.minimumLevel = minimumLevel
        self.sink = sink
        self.redactor = redactor
        self.now = now
    }

    /// The log behind ``disabled``: no sink, so nothing is written or built.
    private init() {
        category = ""
        minimumLevel = .info
        sink = nil
        redactor = nil
        now = { Date() }
    }

    /// Writes a message at `level`, if the level reaches ``minimumLevel``.
    ///
    /// Use it when the level is decided at run time; otherwise call the method named after the level.
    public func log(level: LogLevel, _ message: @autoclosure () -> LogMessage) {
        guard let sink, level >= minimumLevel else { return }
        sink.record(LogEntry(
            level: level,
            category: category,
            message: message().rendered(with: redactor),
            date: now()
        ))
    }

    /// Writes a message that helps while developing: values, branches taken, timings.
    public func debug(_ message: @autoclosure () -> LogMessage) {
        log(level: .debug, message())
    }

    /// Writes a message that helps understand what the app did.
    public func info(_ message: @autoclosure () -> LogMessage) {
        log(level: .info, message())
    }

    /// Writes a message about something worth noticing that isn't a problem: a setting changed, a fallback used.
    public func notice(_ message: @autoclosure () -> LogMessage) {
        log(level: .notice, message())
    }

    /// Writes a message about a problem the app recovered from.
    public func warning(_ message: @autoclosure () -> LogMessage) {
        log(level: .warning, message())
    }

    /// Writes a message about a failure: something the person asked for, or the app needed, didn't happen.
    public func error(_ message: @autoclosure () -> LogMessage) {
        log(level: .error, message())
    }
}
