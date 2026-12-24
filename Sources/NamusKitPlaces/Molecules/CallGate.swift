import Synchronization

/// Calls of chosen kinds kept waiting until they're released: how a stand-in lets a test hold a kind of call, to see
/// what the code under test does while it's slow.
///
/// A call passes the gate at once while its kind isn't held. A held one waits until its kind is released, and the
/// calls released together go on in the order they came. A call whose task is cancelled while it waits goes on at once,
/// told it was cancelled, so a stand-in can fail it as a network adapter fails a request it gives up on.
final class CallGate<Kind: Hashable & Sendable>: Sendable {
    /// A call waiting for its kind to be released.
    private struct Waiter {
        let kind: Kind
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var heldKinds: Set<Kind> = []
        /// The waiting calls, by the number each was given in the order they came.
        var waiters: [Int: Waiter] = [:]
        var lastNumber = 0
    }

    private let state = Mutex(State())

    /// Holds the calls of `kind` that come from now on, until ``release(_:)``.
    func hold(_ kind: Kind) {
        state.withLock { _ = $0.heldKinds.insert(kind) }
    }

    /// Lets the waiting calls of `kind` go on, in the order they came, and stops holding the calls that follow.
    func release(_ kind: Kind) {
        let released = state.withLock { state in
            state.heldKinds.remove(kind)
            let waiters = state.waiters.filter { $0.value.kind == kind }.sorted { $0.key < $1.key }
            for (number, _) in waiters {
                state.waiters[number] = nil
            }
            return waiters.map(\.value.continuation)
        }
        for continuation in released {
            continuation.resume()
        }
    }

    /// Returns at once while `kind` isn't held, or else once it's released.
    ///
    /// - Returns: False when the task is cancelled while it waits; true otherwise.
    func pass(_ kind: Kind) async -> Bool {
        let number = state.withLock { state -> Int? in
            guard state.heldKinds.contains(kind) else { return nil }
            state.lastNumber += 1
            return state.lastNumber
        }
        guard let number else { return true }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                // Released or cancelled since the check above, it goes on at once.
                let waits = state.withLock { state in
                    guard state.heldKinds.contains(kind), !Task.isCancelled else { return false }
                    state.waiters[number] = Waiter(kind: kind, continuation: continuation)
                    return true
                }
                if !waits {
                    continuation.resume()
                }
            }
        } onCancel: {
            state.withLock { $0.waiters.removeValue(forKey: number) }?.continuation.resume()
        }
        return !Task.isCancelled
    }
}
