import Synchronization

/// The failures a test has set for a store's operations, and how often each operation was called.
final class Faults<Operation: Hashable & Sendable>: Sendable {
    private struct State {
        var failures: [Operation: any Error] = [:]
        var callCounts: [Operation: Int] = [:]
    }

    private let state = Mutex(State())

    /// Makes every later call to `operations` throw `error`.
    func fail(_ operations: Set<Operation>, with error: any Error) {
        state.withLock { state in
            for operation in operations {
                state.failures[operation] = error
            }
        }
    }

    /// Makes every operation work again.
    func removeAll() {
        state.withLock { $0.failures.removeAll() }
    }

    /// How many times `operation` was called.
    func callCount(of operation: Operation) -> Int {
        state.withLock { $0.callCounts[operation, default: 0] }
    }

    /// Counts a call to `operation`, and throws the error set for it, if any.
    func check(_ operation: Operation) throws {
        let failure = state.withLock { state in
            state.callCounts[operation, default: 0] += 1
            return state.failures[operation]
        }
        if let failure {
            throw failure
        }
    }
}
