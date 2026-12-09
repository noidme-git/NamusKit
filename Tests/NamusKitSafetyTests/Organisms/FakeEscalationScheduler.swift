import Foundation
import NamusKitSafety
import Synchronization

/// Stands in for the app's server: it holds the missed check-ins it's given, by incident, and fails, loses its
/// answers or holds calls as a test says.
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
        case answerLost
    }

    private struct State {
        var held: [UUID: Held] = [:]
        var calls: [String] = []
        var failuresLeft = 0
        var lostAnswersLeft = 0
        var isHolding = false
        var heldCalls: [CheckedContinuation<Void, Never>] = []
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

    /// Makes the next `times` calls fail before they reach it.
    func fail(times: Int) {
        state.withLock { $0.failuresLeft = times }
    }

    /// Makes the next `times` schedules take effect and then fail, as a call whose answer is lost on the way back.
    func loseAnswers(times: Int) {
        state.withLock { $0.lostAnswersLeft = times }
    }

    /// Holds every call from now until ``release()``, before it reaches it, as a slow network would.
    func hold() {
        state.withLock { $0.isHolding = true }
    }

    /// How many calls are held now.
    var heldCallCount: Int {
        state.withLock { $0.heldCalls.count }
    }

    /// Lets the held calls go on, and those after them go at once.
    func release() {
        let held = state.withLock { state in
            state.isHolding = false
            defer { state.heldCalls = [] }
            return state.heldCalls
        }
        held.forEach { $0.resume() }
    }

    func schedule(_ alert: SafetyAlert, at date: Date, to recipients: [Recipient]) async throws {
        let held = Held(alert: alert, date: date, recipients: recipients)
        try await call("schedule", canLoseAnswer: true) { $0.held[alert.incidentID] = held }
    }

    func removeAlert(forIncident incidentID: UUID) async throws {
        try await call("remove", canLoseAnswer: false) { $0.held[incidentID] = nil }
    }

    /// Records a call, waits while calls are held, and makes `change` unless the call fails first.
    private func call(
        _ name: String,
        canLoseAnswer: Bool,
        change: @Sendable (inout State) -> Void
    ) async throws {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let goesNow = state.withLock { state -> Bool in
                state.calls.append(name)
                guard state.isHolding else { return true }
                state.heldCalls.append(continuation)
                return false
            }
            if goesNow {
                continuation.resume()
            }
        }
        let failure = state.withLock { state -> Failure? in
            if state.failuresLeft > 0 {
                state.failuresLeft -= 1
                return .unreachable
            }
            change(&state)
            if canLoseAnswer, state.lostAnswersLeft > 0 {
                state.lostAnswersLeft -= 1
                return .answerLost
            }
            return nil
        }
        if let failure {
            throw failure
        }
    }
}
