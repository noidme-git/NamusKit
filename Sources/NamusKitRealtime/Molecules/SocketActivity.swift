import Synchronization

/// When an open socket last showed it's alive by carrying traffic: a message received, or a write finished.
///
/// The heartbeat reads it so that a busy socket isn't taken for a dead one: a pong waits behind the data ahead of it,
/// so on a slow link a socket can be busy for longer than a ping may take.
final class SocketActivity: Sendable {
    private struct State {
        var lastTraffic: Duration
        var writeStartedAt: Duration?
    }

    private let state: Mutex<State>

    /// Starts the record with the moment the socket opened, on the connection's stopwatch.
    init(openedAt: Duration) {
        state = Mutex(State(lastTraffic: openedAt))
    }

    /// Notes a message received at `time`.
    func messageReceived(at time: Duration) {
        state.withLock { $0.lastTraffic = max($0.lastTraffic, time) }
    }

    /// Notes a write starting at `time`.
    func writeStarted(at time: Duration) {
        state.withLock { $0.writeStartedAt = time }
    }

    /// Notes the write ending at `time`: a write that went through counts as traffic, one that failed doesn't.
    func writeEnded(at time: Duration, wentThrough: Bool) {
        state.withLock { state in
            state.writeStartedAt = nil
            if wentThrough {
                state.lastTraffic = max(state.lastTraffic, time)
            }
        }
    }

    /// The latest moment, as of `now`, the socket showed it's alive: its last traffic, or `now` while a write has been
    /// going for no longer than `writeAllowance`, as a large message on a slow uplink takes a while. A write going for
    /// longer counts up to the end of its allowance, so a write stuck on a dead socket doesn't keep it alive.
    func lastSignOfLife(at now: Duration, writeAllowance: Duration) -> Duration {
        state.withLock { state in
            guard let startedAt = state.writeStartedAt else {
                return state.lastTraffic
            }
            return max(state.lastTraffic, min(now, startedAt + writeAllowance))
        }
    }
}
