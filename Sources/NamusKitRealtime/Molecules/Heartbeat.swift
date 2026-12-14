import NamusKitCore

/// Checks an open socket with pings, while its traffic doesn't already show it's alive.
///
/// A ping is due one interval after the socket last showed it's alive, by carrying traffic or answering a ping. A
/// ping is missed when its pong doesn't come within one interval and nothing else came from the socket meanwhile:
/// a pong waits behind any data ahead of it, so a busy socket on a slow link is alive even when its pong is late.
enum Heartbeat {
    /// Pings `socket` until too many pings in a row are missed, or a ping fails.
    ///
    /// Each ping is timed from when it's sent, so after the app was suspended the next ping gets its full interval.
    ///
    /// - Parameters:
    ///   - socket: The open socket to check.
    ///   - activity: The socket's traffic, which stands in for a ping while it's recent.
    ///   - interval: The time between pings, and how long each may wait for its pong.
    ///   - missedLimit: How many pings in a row may be missed; at least 1.
    ///   - stopwatch: The clock the pings are timed on.
    ///   - log: Where the pings are logged, under "realtime.heartbeat".
    /// - Returns: Why the socket counts as dead: ``RealtimeError/timedOut`` after too many missed pings, or how a ping
    ///   failed; `nil` when the task was cancelled first.
    static func run(
        on socket: any WebSocket,
        activity: SocketActivity,
        every interval: Duration,
        missedLimit: Int,
        stopwatch: Stopwatch,
        log: Log = .disabled
    ) async -> RealtimeError? {
        var log = log
        log.category = "realtime.heartbeat"
        let limit = max(1, missedLimit)
        // A write may hold the socket up for as long as the pings it delays would take to be missed.
        let writeAllowance = interval * limit
        var missed = 0
        var checkAt = stopwatch.elapsed + interval
        while true {
            do {
                try await stopwatch.sleep(until: checkAt)
            } catch {
                return nil
            }
            let now = stopwatch.elapsed
            let alive = activity.lastSignOfLife(at: now, writeAllowance: writeAllowance)
            if now - alive < interval {
                missed = 0
                checkAt = alive + interval
                continue
            }
            log.debug("Pinging a quiet socket")
            do throws(RealtimeError) {
                try await Deadline.run(within: interval, on: stopwatch, orThrow: RealtimeError.init) {
                    () async throws(RealtimeError) in try await socket.ping()
                }
                log.debug("The pong came")
                missed = 0
            } catch .timedOut {
                if activity.lastSignOfLife(at: stopwatch.elapsed, writeAllowance: writeAllowance) > now {
                    log.debug("The pong is late, but the socket carried traffic meanwhile")
                    missed = 0
                } else {
                    missed += 1
                    if missed >= limit {
                        log.debug("Missed \(missed) ping(s) in a row: the socket counts as dead")
                        return .timedOut
                    }
                    log.warning("Missed \(missed) ping(s) in a row, of \(limit) allowed")
                }
            } catch {
                guard !Task.isCancelled else { return nil }
                log.debug("A ping failed: \(public: error)")
                return error
            }
            checkAt = now + interval
        }
    }

    /// Pings `socket` once, for a check outside the regular heartbeat, such as after a failed handover.
    ///
    /// - Returns: Why the socket counts as dead: ``RealtimeError/timedOut`` when the pong doesn't come within
    ///   `timeout` and nothing else came from the socket meanwhile, or how the ping failed; `nil` when it's alive, or
    ///   the task was cancelled first.
    static func check(
        _ socket: any WebSocket,
        activity: SocketActivity,
        within timeout: Duration,
        stopwatch: Stopwatch
    ) async -> RealtimeError? {
        let sentAt = stopwatch.elapsed
        do throws(RealtimeError) {
            try await Deadline.run(within: timeout, on: stopwatch, orThrow: RealtimeError.init) {
                () async throws(RealtimeError) in try await socket.ping()
            }
            return nil
        } catch .timedOut {
            return activity.lastSignOfLife(at: stopwatch.elapsed, writeAllowance: .zero) > sentAt ? nil : .timedOut
        } catch {
            return Task.isCancelled ? nil : error
        }
    }
}
