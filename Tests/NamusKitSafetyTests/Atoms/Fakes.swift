import Foundation
import NamusKitSafety
import Synchronization

/// Stands in for the app's sender: it records every try, and fails or holds sends as a test says.
final class FakeAlertSender: AlertSender {
    /// One alert to one recipient.
    struct Send: Sendable, Hashable {
        let alert: SafetyAlert
        let recipient: Recipient
    }

    /// What a failing send throws.
    enum Failure: Error {
        case offline
    }

    private struct State {
        var attempts: [Send] = []
        var delivered: [Send] = []
        var failuresLeft: [Recipient: Int] = [:]
        var failing: Set<Recipient> = []
        var failingIncidents: Set<UUID> = []
        var isHolding = false
        var held: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// Every try, in the order they began.
    var attempts: [Send] {
        state.withLock { $0.attempts }
    }

    /// Every send that went, in the order they went.
    var delivered: [Send] {
        state.withLock { $0.delivered }
    }

    /// The kinds of alert that reached `recipient`, in order.
    func kinds(deliveredTo recipient: Recipient) -> [SafetyAlert.Kind] {
        delivered.filter { $0.recipient == recipient }.map(\.alert.kind)
    }

    /// The alerts that reached `recipient`, in order.
    func alerts(deliveredTo recipient: Recipient) -> [SafetyAlert] {
        delivered.filter { $0.recipient == recipient }.map(\.alert)
    }

    /// How many tries `recipient` has had.
    func attemptCount(for recipient: Recipient) -> Int {
        attempts.filter { $0.recipient == recipient }.count
    }

    /// Makes the next `times` sends to `recipient` fail.
    func fail(_ recipient: Recipient, times: Int) {
        state.withLock { $0.failuresLeft[recipient] = times }
    }

    /// Makes every send to `recipient` fail until ``recover(_:)``.
    func failAlways(_ recipient: Recipient) {
        state.withLock { _ = $0.failing.insert(recipient) }
    }

    /// Makes every send of an alert about `incident` fail, to anyone, as a sender that refuses that alert would.
    func failAlways(incident: UUID) {
        state.withLock { _ = $0.failingIncidents.insert(incident) }
    }

    /// Lets sends to `recipient` go again.
    func recover(_ recipient: Recipient) {
        state.withLock { state in
            state.failing.remove(recipient)
            state.failuresLeft[recipient] = nil
        }
    }

    /// Holds every send from now until ``release()``, as a slow network would.
    func hold() {
        state.withLock { $0.isHolding = true }
    }

    /// How many sends are held now.
    var heldCount: Int {
        state.withLock { $0.held.count }
    }

    /// Lets the held sends finish, and those after them go at once.
    func release() {
        let held = state.withLock { state in
            state.isHolding = false
            defer { state.held = [] }
            return state.held
        }
        held.forEach { $0.resume() }
    }

    func send(_ alert: SafetyAlert, to recipient: Recipient) async throws {
        let send = Send(alert: alert, recipient: recipient)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let goesNow = state.withLock { state -> Bool in
                state.attempts.append(send)
                guard state.isHolding else { return true }
                state.held.append(continuation)
                return false
            }
            if goesNow {
                continuation.resume()
            }
        }
        let fails = state.withLock { state -> Bool in
            if state.failing.contains(recipient) || state.failingIncidents.contains(alert.incidentID) {
                return true
            }
            if let left = state.failuresLeft[recipient], left > 0 {
                state.failuresLeft[recipient] = left - 1
                return true
            }
            state.delivered.append(send)
            return false
        }
        if fails {
            throw Failure.offline
        }
    }
}

/// Waits, without sleeping, until `condition` holds: it lets other tasks run between checks, up to a bound.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<10_000 {
        if condition() {
            return true
        }
        await Task.yield()
    }
    return condition()
}

/// Lets other tasks run for a while, so a test can check that something didn't happen.
@MainActor
func settle() async {
    for _ in 0..<500 {
        await Task.yield()
    }
}
