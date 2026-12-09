/// Sends every log entry to several sinks, in order: the system log and a diagnostics buffer, for example.
public struct FanOutLogSink: LogSink {
    /// The sinks every entry goes to, in the order they receive it.
    public let sinks: [any LogSink]

    /// Creates a sink that sends every entry to each of `sinks`, in order.
    public init(_ sinks: [any LogSink]) {
        self.sinks = sinks
    }

    /// Records an entry in every sink.
    public func record(_ entry: LogEntry) {
        for sink in sinks {
            sink.record(entry)
        }
    }
}
