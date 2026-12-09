import Foundation
import NamusKitCore

/// Waits, for a screen model, until the first pending request in its store expires, then has the model read the store
/// again, which ends the request and shows it gone.
///
/// A store ends an expired request only when it's read, so nothing would tell a screen that follows it. It writes
/// under the category of the model that owns it.
@MainActor
final class RequestExpiryWait {
    /// How long after a request's expiration date the store is read again, so a store whose clock runs a little
    /// behind has ended it by then.
    static let margin = Duration.seconds(1)

    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log
    /// The wait under way, which reads the store again once it's over; nil while it waits for nothing.
    private(set) var task: Task<Void, Never>?
    /// The expiration date the wait is for; nil while it waits for none.
    private(set) var awaitedDate: Date?

    /// Creates a wait on `stopwatch`'s clock, dating by `now`, that writes to `log`.
    init(stopwatch: Stopwatch, now: @escaping @Sendable () -> Date, log: Log) {
        self.stopwatch = stopwatch
        self.now = now
        self.log = log
    }

    isolated deinit {
        task?.cancel()
    }

    /// Waits until `date`, and ``margin`` after it, then calls `expired`, which reads the store again and returns the
    /// next expiration date it holds, or nil when it holds none or couldn't be read. A new date replaces the wait, the
    /// same one keeps it, and nil ends it.
    func wait(until date: Date?, then expired: @escaping @MainActor @Sendable () async -> Date?) {
        guard date != awaitedDate else { return }
        cancel()
        guard let date else { return }
        awaitedDate = date
        let delay = max(Duration.time(until: date, from: now()) + Self.margin, .zero)
        log.debug("Waiting \(delay) for a request to expire")
        task = Task { [stopwatch, log] in
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            log.debug("A request's time is up: reading the contacts again")
            if await expired() == date {
                log.warning("A request outlived its expiration date: the store's clock may run behind the app's")
            }
        }
    }

    /// Stops waiting. Stopping a wait for nothing does nothing.
    func cancel() {
        task?.cancel()
        task = nil
        awaitedDate = nil
    }
}
