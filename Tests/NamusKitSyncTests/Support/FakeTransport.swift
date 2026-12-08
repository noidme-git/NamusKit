import Foundation
import NamusKitSync
import Synchronization

/// A transport a test scripts: whether it can carry items, what it answers to each send, and whether it holds sends
/// back until the test releases them. It records every item it's asked to send.
final class FakeTransport: Outbox.Transport {
    private struct State {
        var isReachable = true
        var unreachableDestinations: Set<String> = []
        var outcomes: [Outbox.SendOutcome]
        var otherwise: Outbox.SendOutcome
        var sent: [Outbox.Item] = []
        var isHolding = false
        var answersCancellation = false
        var lastHeldID: UInt64 = 0
        var held: [(id: UInt64, continuation: CheckedContinuation<Outbox.SendOutcome, Never>)] = []
        var cancelledCount = 0
    }

    let keepsAcceptedItems: Bool
    private let state: Mutex<State>

    /// A transport that answers `outcomes` to its first sends, in order, and `otherwise` to the rest.
    init(
        keepsAcceptedItems: Bool = true,
        outcomes: [Outbox.SendOutcome] = [],
        otherwise: Outbox.SendOutcome = .accepted
    ) {
        self.keepsAcceptedItems = keepsAcceptedItems
        state = Mutex(State(outcomes: outcomes, otherwise: otherwise))
    }

    func canCarry(_ item: Outbox.Item) async -> Bool {
        state.withLock { $0.isReachable && !$0.unreachableDestinations.contains(item.destination) }
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        let (outcome, holds, id) = state.withLock { state in
            state.sent.append(item)
            let outcome = state.outcomes.isEmpty ? state.otherwise : state.outcomes.removeFirst()
            state.lastHeldID += 1
            return (outcome, state.isHolding, state.lastHeldID)
        }
        guard holds else { return outcome }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Released meanwhile: answer at once.
                let answersNow = self.state.withLock { state in
                    guard state.isHolding else { return true }
                    state.held.append((id, continuation))
                    return false
                }
                if answersNow {
                    continuation.resume(returning: outcome)
                }
            }
        } onCancel: {
            // A transport that honours cancellation answers at once that it couldn't send.
            let continuation = self.state.withLock { state -> CheckedContinuation<Outbox.SendOutcome, Never>? in
                guard state.answersCancellation, let index = state.held.firstIndex(where: { $0.id == id }) else {
                    return nil
                }
                state.cancelledCount += 1
                return state.held.remove(at: index).continuation
            }
            continuation?.resume(returning: .unavailable)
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

    /// How many held sends were cancelled and answered at once.
    var cancelledCount: Int {
        state.withLock { $0.cancelledCount }
    }

    /// Makes the transport hold every send back until ``releaseNext(with:)``; with `answersCancellation`, a held
    /// send that's cancelled answers ``Outbox/SendOutcome/unavailable`` at once, as the transport contract asks.
    func hold(answersCancellation: Bool = false) {
        state.withLock { state in
            state.isHolding = true
            state.answersCancellation = answersCancellation
        }
    }

    /// Ends the oldest send held back, with `outcome`.
    func releaseNext(with outcome: Outbox.SendOutcome = .accepted) {
        let continuation = state.withLock { state in
            state.held.isEmpty ? nil : state.held.removeFirst().continuation
        }
        continuation?.resume(returning: outcome)
    }

    /// Stops holding sends back, and ends those held with `outcome`.
    func releaseAll(with outcome: Outbox.SendOutcome = .accepted) {
        let held = state.withLock { state in
            state.isHolding = false
            defer { state.held = [] }
            return state.held
        }
        held.forEach { $0.continuation.resume(returning: outcome) }
    }
}
