import Synchronization
import Testing
@testable import NamusKitTesting

/// Waiters kept under a lock, as the clocks and the stub server keep them.
private final class WaiterTable: Sendable {
    let waiters = Mutex(CountWaiters())

    /// Whether no waiter is left in the table.
    var isEmpty: Bool {
        waiters.withLock { $0.takeReady(reaching: .max).isEmpty }
    }
}

@Suite(.timeLimit(.minutes(1))) struct CountWaitersTests {
    @Test func cancellingAWaitThatIsAlreadyQueuedTakesItsWaiterBackAndEndsIt() async {
        let table = WaiterTable()
        let id = table.waiters.withLock { $0.makeID() }
        let (queued, queuedContinuation) = AsyncStream<Void>.makeStream()

        let wait = Task {
            await CountWaiters.wait { continuation in
                table.waiters.withLock { $0.add(continuation, id: id, count: 1) }
                queuedContinuation.yield()
                return true
            } dequeue: {
                table.waiters.withLock { $0.remove(id) }
            }
        }
        for await _ in queued { break }

        wait.cancel()
        await wait.value

        #expect(table.isEmpty)
    }

    @Test func aWaiterIsReadyOnceTheCountReachesItsNumber() async {
        let table = WaiterTable()
        let id = table.waiters.withLock { $0.makeID() }
        let (queued, queuedContinuation) = AsyncStream<Void>.makeStream()

        let wait = Task {
            await CountWaiters.wait { continuation in
                table.waiters.withLock { $0.add(continuation, id: id, count: 2) }
                queuedContinuation.yield()
                return true
            } dequeue: {
                table.waiters.withLock { $0.remove(id) }
            }
        }
        for await _ in queued { break }

        #expect(table.waiters.withLock { $0.takeReady(reaching: 1) }.isEmpty)
        let ready = table.waiters.withLock { $0.takeReady(reaching: 2) }
        #expect(ready.count == 1)
        ready.forEach { $0.resume() }
        await wait.value
        #expect(table.isEmpty)
    }
}
