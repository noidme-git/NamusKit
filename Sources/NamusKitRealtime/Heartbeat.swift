/// Checks an open socket with pings: one every interval, each missed when its pong doesn't come before the next is
/// due.
enum Heartbeat {
    /// Pings `socket` until too many pings in a row go unanswered, or a ping fails.
    ///
    /// Each ping is timed from when it's sent, so after the app was suspended the next ping gets its full interval.
    ///
    /// - Parameters:
    ///   - socket: The open socket to check.
    ///   - interval: The time between pings, and how long each may wait for its pong.
    ///   - missedLimit: How many pings in a row may go unanswered; at least 1.
    ///   - timeline: The clock the pings are timed on.
    /// - Returns: Why the socket counts as dead: ``RealtimeError/timedOut`` after too many unanswered pings, or how a
    ///   ping failed; `nil` when the task was cancelled first.
    static func run(
        on socket: any WebSocket,
        every interval: Duration,
        missedLimit: Int,
        timeline: Timeline
    ) async -> RealtimeError? {
        let limit = max(1, missedLimit)
        var missed = 0
        var pingAt = timeline.now + interval
        while true {
            do {
                try await timeline.sleep(until: pingAt)
            } catch {
                return nil
            }
            let sentAt = timeline.now
            do throws(RealtimeError) {
                try await withDeadline(interval, on: timeline) { () async throws(RealtimeError) in
                    try await socket.ping()
                }
                missed = 0
            } catch .timedOut {
                missed += 1
                if missed >= limit {
                    return .timedOut
                }
            } catch {
                return Task.isCancelled ? nil : error
            }
            pingAt = sentAt + interval
        }
    }
}
