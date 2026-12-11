import NamusKitCore

/// Decides whether a repeated log line is written now: once per key, then again only after an interval on the app's
/// clock, so a list of failing rows writes a line now and then rather than one per row it draws.
@MainActor
final class LogThrottle {
    private let stopwatch: Stopwatch
    private let interval: Duration
    private var lastWritten: [String: Duration] = [:]

    /// A throttle that lets each key through once per `interval` read from `stopwatch`.
    init(stopwatch: Stopwatch, interval: Duration) {
        self.stopwatch = stopwatch
        self.interval = interval
    }

    /// Whether a line for `key` may be written now; when it may, the interval starts again.
    func allows(_ key: String) -> Bool {
        let now = stopwatch.elapsed
        if let last = lastWritten[key], now - last < interval { return false }
        lastWritten[key] = now
        return true
    }
}
