import Synchronization

/// The failures a test has set for a store's operations, and how many calls to each operation have returned.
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

    /// How many calls to `operation` have returned, failed ones included.
    func callCount(of operation: Operation) -> Int {
        state.withLock { $0.callCounts[operation, default: 0] }
    }

    /// Makes a call to `operation`: throws the error set for it, if any, and otherwise runs `call`, which goes to the
    /// store underneath. The call is counted once it returns, failed or not, so a count read from another task never
    /// takes in a call still under way, whose change may not be in the store yet.
    func perform<Result>(_ operation: Operation, _ call: () throws -> Result) throws -> Result {
        defer {
            state.withLock { $0.callCounts[operation, default: 0] += 1 }
        }
        if let failure = state.withLock({ $0.failures[operation] }) {
            throw failure
        }
        return try call()
    }
}
