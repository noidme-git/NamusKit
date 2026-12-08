import Foundation
import NamusKitSync
import Synchronization

/// A transport a test scripts: whether it can carry items, what it answers to each send, and whether it holds sends
/// back until the test releases them. It records every item it's asked to send.
final class FakeTransport: Transport {
    private struct State {
        var isReachable = true
        var unreachableDestinations: Set<String> = []
        var outcomes: [SendOutcome]
        var otherwise: SendOutcome
        var sent: [Outbox.Item] = []
        var isHolding = false
        var held: [CheckedContinuation<SendOutcome, Never>] = []
    }

    let keepsAcceptedItems: Bool
    private let state: Mutex<State>

    /// A transport that answers `outcomes` to its first sends, in order, and `otherwise` to the rest.
    init(keepsAcceptedItems: Bool = true, outcomes: [SendOutcome] = [], otherwise: SendOutcome = .accepted) {
        self.keepsAcceptedItems = keepsAcceptedItems
        state = Mutex(State(outcomes: outcomes, otherwise: otherwise))
    }

    func canCarry(_ item: Outbox.Item) async -> Bool {
        state.withLock { $0.isReachable && !$0.unreachableDestinations.contains(item.destination) }
    }

    func send(_ item: Outbox.Item) async -> SendOutcome {
        let (outcome, holds) = state.withLock { state in
            state.sent.append(item)
            let outcome = state.outcomes.isEmpty ? state.otherwise : state.outcomes.removeFirst()
            return (outcome, state.isHolding)
        }
        guard holds else { return outcome }
        return await withCheckedContinuation { continuation in
            // Released meanwhile: answer at once.
            let answersNow = state.withLock { state in
                guard state.isHolding else { return true }
                state.held.append(continuation)
                return false
            }
            if answersNow {
                continuation.resume(returning: outcome)
            }
        }
    }

    /// The IDs of the items the transport was asked to send, in order.
    var sentIDs: [String] {
        state.withLock { $0.sent.map(\.id) }
    }

    /// The items the transport was asked to send, in order.
    var sent: [Outbox.Item] {
        state.withLock { $0.sent }
    }

    /// How many sends the transport is holding back.
    var heldCount: Int {
        state.withLock { $0.held.count }
    }

    /// Makes the transport able, or not, to carry items to any destination.
    func setReachable(_ isReachable: Bool) {
        state.withLock { $0.isReachable = isReachable }
    }

    /// Makes the transport unable to carry items to `destination`.
    func makeUnreachable(_ destination: String) {
        state.withLock { _ = $0.unreachableDestinations.insert(destination) }
    }

    /// Makes the transport hold every send back until ``releaseNext(with:)``.
    func hold() {
        state.withLock { $0.isHolding = true }
    }

    /// Ends the oldest send held back, with `outcome`.
    func releaseNext(with outcome: SendOutcome = .accepted) {
        let continuation = state.withLock { state in
            state.held.isEmpty ? nil : state.held.removeFirst()
        }
        continuation?.resume(returning: outcome)
    }

    /// Stops holding sends back, and ends those held with `outcome`.
    func releaseAll(with outcome: SendOutcome = .accepted) {
        let held = state.withLock { state in
            state.isHolding = false
            defer { state.held = [] }
            return state.held
        }
        held.forEach { $0.resume(returning: outcome) }
    }
}
