import Foundation
import NamusKitSafety
import Synchronization

/// Stands in for the app's server: it holds the missed check-ins it's given, by incident, and fails as a test says.
final class FakeEscalationScheduler: EscalationScheduler {
    /// A missed check-in it holds.
    struct Held: Sendable, Hashable {
        let alert: SafetyAlert
        let date: Date
        let recipients: [Recipient]
    }

    /// What a failing call throws.
    enum Failure: Error {
        case unreachable
    }

    private struct State {
        var held: [UUID: Held] = [:]
        var calls: [String] = []
        var failuresLeft = 0
    }

    private let state = Mutex(State())

    /// What it holds now, by date.
    var held: [Held] {
        state.withLock { $0.held.values.sorted { $0.date < $1.date } }
    }

    /// Each call, failed ones too, in order: "schedule" or "remove".
    var calls: [String] {
        state.withLock { $0.calls }
    }

    /// Makes the next `times` calls fail.
    func fail(times: Int) {
        state.withLock { $0.failuresLeft = times }
    }

    func schedule(_ alert: SafetyAlert, at date: Date, to recipients: [Recipient]) async throws {
        try call("schedule") { $0.held[alert.incidentID] = Held(alert: alert, date: date, recipients: recipients) }
    }

    func removeAlert(forIncident incidentID: UUID) async throws {
        try call("remove") { $0.held[incidentID] = nil }
    }

    /// Records a call, and makes `change` unless the call fails.
    private func call(_ name: String, change: (inout State) -> Void) throws {
        let fails = state.withLock { state -> Bool in
            state.calls.append(name)
            guard state.failuresLeft == 0 else {
                state.failuresLeft -= 1
                return true
            }
            change(&state)
            return false
        }
        if fails {
            throw Failure.unreachable
        }
    }
}
