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

    /// Makes the writer for a subsystem and category: the system's logger, or a stand-in in tests.
    private let makeWriter: @Sendable (_ subsystem: String, _ category: String) -> any SystemLogWriter
    /// One writer per category, made on first use.
    private let writers = Mutex<[String: any SystemLogWriter]>([:])

    /// Creates a sink that logs under `subsystem`.
    ///
    /// - Parameters:
    ///   - subsystem: The subsystem entries are logged under, usually the app's bundle identifier.
    ///   - privacy: Whether the system log shows the messages; `.private` by default, so it hides them.
    public convenience init(subsystem: String, privacy: Privacy = .private) {
        self.init(subsystem: subsystem, privacy: privacy) { subsystem, category in
            Logger(subsystem: subsystem, category: category)
        }
    }

    /// Creates a sink that writes through the writers `makeWriter` makes, for tests.
    init(
        subsystem: String,
        privacy: Privacy = .private,
        makeWriter: @escaping @Sendable (_ subsystem: String, _ category: String) -> any SystemLogWriter
    ) {
        self.subsystem = subsystem
        self.privacy = privacy
        self.makeWriter = makeWriter
    }

    /// Writes an entry to the system log.
    public func record(_ entry: LogEntry) {
        let writer = writers.withLock { writers in
            if let writer = writers[entry.category] { return writer }
            let writer = makeWriter(subsystem, entry.category)
            writers[entry.category] = writer
            return writer
        }
        let type = Self.type(for: entry.level)
        switch privacy {
        case .private:
            writer.writePrivate(entry.message, type: type)
        case .public:
            writer.writePublic(entry.message, type: type)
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

/// Where a system log sink writes one category's entries: the system's `Logger`, or a stand-in in tests.
///
/// The system needs each message's privacy as a constant, so each privacy has a method of its own.
protocol SystemLogWriter: Sendable {
    /// Writes `message` at `type`, hidden as `<private>` wherever the system hides private data.
    func writePrivate(_ message: String, type: OSLogType)
    /// Writes `message` at `type`, shown in full.
    func writePublic(_ message: String, type: OSLogType)
}

extension Logger: SystemLogWriter {
    func writePrivate(_ message: String, type: OSLogType) {
        log(level: type, "\(message, privacy: .private)")
    }

    func writePublic(_ message: String, type: OSLogType) {
        log(level: type, "\(message, privacy: .public)")
    }
}
