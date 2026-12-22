/// Tasks waiting for a count to reach a number, such as a test waiting until the code under test has sent two
/// requests or started three sleeps.
///
/// The type that owns the count keeps one of these beside the count, under the same lock, adds a waiter when a task
/// asks to wait, and calls ``takeReady(reaching:)`` whenever the count grows. A waiting task that's cancelled stops
/// waiting, so a test with a time limit fails instead of hanging.
///
/// Shared within the package: the doubles here and NamusKitTesting's stub server keep their counts with it.
package struct CountWaiters {
    private struct Waiter {
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private var lastID: UInt64 = 0
    private var waiters: [UInt64: Waiter] = [:]

    /// No waiters yet.
    package init() {}

    /// A new identifier for a waiter, to take it back with ``remove(_:)`` if its task is cancelled.
    package mutating func makeID() -> UInt64 {
        lastID += 1
        return lastID
    }

    /// Adds a waiter that ``takeReady(reaching:)`` gives back once the count reaches `count`.
    package mutating func add(_ continuation: CheckedContinuation<Void, Never>, id: UInt64, count: Int) {
        waiters[id] = Waiter(count: count, continuation: continuation)
    }

    /// Takes back the waiter with `id`, if it's still waiting.
    package mutating func remove(_ id: UInt64) -> CheckedContinuation<Void, Never>? {
        waiters.removeValue(forKey: id)?.continuation
    }

    /// Takes every waiter waiting for `count` or less, for the caller to resume once it has let go of its lock.
    package mutating func takeReady(reaching count: Int) -> [CheckedContinuation<Void, Never>] {
        let ready = waiters.filter { $0.value.count <= count }
        for id in ready.keys {
            waiters[id] = nil
        }
        return ready.values.map(\.continuation)
    }

    /// Waits until `enqueue` says the count is reached, or the task is cancelled.
    ///
    /// - Parameters:
    ///   - enqueue: Under the owner's lock: returns false when the count is already reached or the task is cancelled,
    ///     so the wait ends at once; otherwise adds the continuation as a waiter and returns true.
    ///   - dequeue: Under the owner's lock: takes the waiter back, when the task is cancelled.
    package static func wait(
        enqueue: (CheckedContinuation<Void, Never>) -> Bool,
        dequeue: @Sendable () -> CheckedContinuation<Void, Never>?
    ) async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if !enqueue(continuation) {
                    continuation.resume()
                }
            }
        } onCancel: {
            dequeue()?.resume()
        }
    }
}
