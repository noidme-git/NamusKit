import os
import Synchronization

/// Writes log entries to the system log, where Console and `log stream` show them.
///
/// Entries go under the sink's subsystem and their own category, at the matching log type: debug, info, default for
/// a notice, and error for a warning or an error, as Apple's own `Logger.warning` does.
///
/// Messages are private unless the sink is made with `privacy: .public`, as Apple's logger treats any text it's
/// given: the system shows them while a debugger is attached and hides them as `<private>` everywhere else, in the
/// logs a sysdiagnose collects too. Make the sink public only where showing every message is safe, such as in a debug
/// build:
///
/// ```swift
/// #if DEBUG
/// let sink = SystemLogSink(subsystem: "com.example.app", privacy: .public)
/// #else
/// let sink = SystemLogSink(subsystem: "com.example.app")
/// #endif
/// ```
public final class SystemLogSink: LogSink {
    /// Whether the system log shows messages or hides them.
    public enum Privacy: Sendable {
        /// The system hides messages as `<private>`, except while a debugger is attached or a logging profile turns
        /// private data on. Apple's default for text.
        case `private`
        /// The system shows messages in full: in Console, `log stream`, and the logs a sysdiagnose collects.
        case `public`
    }

    /// The subsystem entries are logged under, usually the app's bundle identifier.
    public let subsystem: String
    /// Whether the system log shows the messages or hides them.
    public let privacy: Privacy

    /// One system logger per category, made on first use.
    private let loggers = Mutex<[String: Logger]>([:])

    /// Creates a sink that logs under `subsystem`.
    ///
    /// - Parameters:
    ///   - subsystem: The subsystem entries are logged under, usually the app's bundle identifier.
    ///   - privacy: Whether the system log shows the messages; `.private` by default, so it hides them.
    public init(subsystem: String, privacy: Privacy = .private) {
        self.subsystem = subsystem
        self.privacy = privacy
    }

    /// Writes an entry to the system log.
    public func record(_ entry: LogEntry) {
        let logger = loggers.withLock { loggers in
            if let logger = loggers[entry.category] { return logger }
            let logger = Logger(subsystem: subsystem, category: entry.category)
            loggers[entry.category] = logger
            return logger
        }
        let type = Self.type(for: entry.level)
        // The system needs each privacy as a constant in the message, so each has a call of its own.
        switch privacy {
        case .private:
            logger.log(level: type, "\(entry.message, privacy: .private)")
        case .public:
            logger.log(level: type, "\(entry.message, privacy: .public)")
        }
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
