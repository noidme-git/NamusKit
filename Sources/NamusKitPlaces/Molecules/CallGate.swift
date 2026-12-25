import Synchronization

/// Calls of chosen kinds kept waiting until they're released: how a stand-in lets a test hold a kind of call, to see
/// what the code under test does while it's slow.
///
/// A call passes the gate at once while its kind isn't held. A held one waits until its kind is released, and the
/// calls released go on one at a time, in the order they came: each goes on once the one before it is back on its
/// actor. A call waits on its caller's actor, so a stand-in actor that records a call and then passes the gate, and
/// does the call's work in the same turn, answers the calls released in the order they came. A call whose task is
/// cancelled while it waits goes on at once, told it was cancelled, so a stand-in can fail it as a network adapter
/// fails a request it gives up on.
final class CallGate<Kind: Hashable & Sendable>: Sendable {
    /// A call waiting for its kind to be released.
    private struct Waiter {
        let kind: Kind
        /// Resumed with true when the call goes on as released, and so hands the release on to the next, or with
        /// false when it goes on because its task was cancelled.
        let continuation: CheckedContinuation<Bool, Never>
    }

    private struct State {
        var heldKinds: Set<Kind> = []
        /// The waiting calls, by the number each was given in the order they came.
        var waiters: [Int: Waiter] = [:]
        var lastNumber = 0
        /// The numbers of the calls released and not yet gone on, in the order they came.
        var released: [Int] = []
        /// Whether a released call has been told to go on and isn't back on its actor yet.
        var isHandingOn = false

        /// The next released call still waiting, taken out of the line, with the hand-on marked while there's one.
        mutating func nextReleased() -> CheckedContinuation<Bool, Never>? {
            while !released.isEmpty {
                if let waiter = waiters.removeValue(forKey: released.removeFirst()) {
                    isHandingOn = true
                    return waiter.continuation
                }
            }
            isHandingOn = false
            return nil
        }
    }

    private let state = Mutex(State())

    /// Holds the calls of `kind` that come from now on, until ``release(_:)``.
    func hold(_ kind: Kind) {
        state.withLock { _ = $0.heldKinds.insert(kind) }
    }

    /// Lets the waiting calls of `kind` go on, one at a time in the order they came, and stops holding the calls that
    /// follow.
    func release(_ kind: Kind) {
        let first = state.withLock { state -> CheckedContinuation<Bool, Never>? in
            state.heldKinds.remove(kind)
            let lined = Set(state.released)
            state.released += state.waiters.filter { $0.value.kind == kind && !lined.contains($0.key) }.keys.sorted()
            return state.isHandingOn ? nil : state.nextReleased()
        }
        first?.resume(returning: true)
    }

    /// Returns at once while `kind` isn't held, or else once it's released, on the caller's actor.
    ///
    /// - Returns: False when the task is cancelled while it waits; true otherwise.
    nonisolated(nonsending) func pass(_ kind: Kind) async -> Bool {
        let number = state.withLock { state -> Int? in
            guard state.heldKinds.contains(kind) else { return nil }
            state.lastNumber += 1
            return state.lastNumber
        }
        guard let number else { return true }
        let isReleased = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                // Released or cancelled since the check above, it goes on at once.
                let waits = state.withLock { state in
                    guard state.heldKinds.contains(kind), !Task.isCancelled else { return false }
                    state.waiters[number] = Waiter(kind: kind, continuation: continuation)
                    return true
                }
                if !waits {
                    continuation.resume(returning: false)
                }
            }
        } onCancel: {
            state.withLock { $0.waiters.removeValue(forKey: number) }?.continuation.resume(returning: false)
        }
        if isReleased {
            // Back on its actor, it lets the next released call go on, which waits for this turn to end.
            state.withLock { $0.nextReleased() }?.resume(returning: true)
        }
        return !Task.isCancelled
    }
}
