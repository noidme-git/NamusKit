import os
import Synchronization

/// Writes log entries to the system log, where Console and `log stream` show them.
///
/// Entries go under the sink's subsystem and their own category, at the matching log type: debug, info, default for
/// a notice, and error for a warning or an error, as Apple's own `Logger.warning` does.
///
/// Messages are marked public. The system would otherwise show them as `<private>` outside a debugging session,
/// which makes the log useless; keep them free of personal data, as every message must be (see ``LogMessage``).
public final class SystemLogSink: LogSink {
    /// The subsystem entries are logged under, usually the app's bundle identifier.
    public let subsystem: String

    /// One system logger per category, made on first use.
    private let loggers = Mutex<[String: Logger]>([:])

    /// Creates a sink that logs under `subsystem`.
    public init(subsystem: String) {
        self.subsystem = subsystem
    }

    /// Writes an entry to the system log.
    public func record(_ entry: LogEntry) {
        let logger = loggers.withLock { loggers in
            if let logger = loggers[entry.category] { return logger }
            let logger = Logger(subsystem: subsystem, category: entry.category)
            loggers[entry.category] = logger
            return logger
        }
        logger.log(level: Self.type(for: entry.level), "\(entry.message, privacy: .public)")
    }

    /// The system log type a level is written at.
    static func type(for level: LogLevel) -> OSLogType {
        switch level {
        case .debug: .debug
        case .info: .info
        case .notice: .default
        case .warning, .error: .error
        }
    }
}
