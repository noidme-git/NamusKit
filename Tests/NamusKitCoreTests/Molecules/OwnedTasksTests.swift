import Testing
@testable import NamusKitCore

/// An object's own tasks: one per key, the one replaced cancelled, and every one cancelled when they're let go.
struct OwnedTasksTests {
    enum Key: Hashable, Sendable {
        case first, second
    }

    /// A task that runs until it's cancelled.
    func waitingTask() -> Task<Void, Never> {
        Task {
            while !Task.isCancelled {
                await Task.yield()
            }
        }
    }

    @Test("Running a key's task cancels the one it replaces, and leaves other keys' alone")
    func replaces() {
        let tasks = OwnedTasks<Key>()
        let replaced = waitingTask()
        let other = waitingTask()
        let replacement = waitingTask()
        tasks.run(.first, replaced)
        tasks.run(.second, other)
        tasks.run(.first, replacement)
        #expect(replaced.isCancelled)
        #expect(!other.isCancelled)
        #expect(!replacement.isCancelled)
        tasks.cancelAll()
        #expect(replacement.isCancelled)
        #expect(other.isCancelled)
    }

    @Test("A key's task is the last one run, until it's cancelled or finished")
    func taskForKey() {
        let tasks = OwnedTasks<Key>()
        let replaced = waitingTask()
        let running = waitingTask()
        #expect(tasks.task(for: .first) == nil)
        tasks.run(.first, replaced)
        tasks.run(.first, running)
        #expect(tasks.task(for: .first) == running)
        tasks.finish(.first)
        #expect(tasks.task(for: .first) == nil)
        tasks.run(.first, running)
        tasks.cancel(.first)
        #expect(tasks.task(for: .first) == nil)
        #expect(running.isCancelled)
    }

    @Test("Cancelling a key cancels its task alone")
    func cancelsOne() {
        let tasks = OwnedTasks<Key>()
        let first = waitingTask()
        let second = waitingTask()
        tasks.run(.first, first)
        tasks.run(.second, second)
        tasks.cancel(.first)
        #expect(first.isCancelled)
        #expect(!second.isCancelled)
        tasks.cancelAll()
        #expect(second.isCancelled)
    }

    @Test("A finished key's task is forgotten, not cancelled, and nothing cancels it later")
    func finishForgets() {
        let tasks = OwnedTasks<Key>()
        let done = waitingTask()
        tasks.run(.first, done)
        tasks.finish(.first)
        #expect(!done.isCancelled)
        tasks.cancelAll()
        #expect(!done.isCancelled)
        done.cancel()
    }

    @Test("Letting the tasks go cancels every one")
    func cancelsWhenReleased() {
        let first = waitingTask()
        let second = waitingTask()
        do {
            let tasks = OwnedTasks<Key>()
            tasks.run(.first, first)
            tasks.run(.second, second)
        }
        #expect(first.isCancelled)
        #expect(second.isCancelled)
    }
}

/// Following a stream until stopped. Each test runs on the main actor, where the follow task runs too, so the task
/// gets its turn only when the test awaits: what the stream holds as the task is cancelled is set by hand, with no
/// waiting on timing.
@MainActor
@Suite("An object's tasks: following a stream", .timeLimit(.minutes(1)))
struct OwnedTasksFollowingTests {
    enum Key: Hashable, Sendable {
        case following
    }

    /// What a follow applied, in order, and a stream that ticks once for each.
    @MainActor
    final class Applied {
        var values: [Int] = []
        let ticks: AsyncStream<Void>
        private let tick: AsyncStream<Void>.Continuation

        init() {
            (ticks, tick) = AsyncStream.makeStream(of: Void.self)
        }

        func append(_ value: Int) {
            values.append(value)
            tick.yield()
        }
    }

    @Test("Updates are applied in order until the stream ends")
    func appliesInOrder() async {
        let tasks = OwnedTasks<Key>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        let task = tasks.follow(.following, updates, log: .disabled) { applied.append($0) }
        continuation.yield(1)
        continuation.yield(2)
        continuation.finish()
        await task.value
        #expect(applied.values == [1, 2])
    }

    @Test("A cancelled follow applies nothing, not even what the stream had buffered")
    func cancelledDropsBuffered() async {
        let tasks = OwnedTasks<Key>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        let task = tasks.follow(.following, updates, log: .disabled) { applied.append($0) }
        // The task hasn't had a turn: the update waits in the stream's buffer as the key is cancelled.
        continuation.yield(1)
        tasks.cancel(.following)
        continuation.yield(2)
        continuation.finish()
        await task.value
        #expect(applied.values.isEmpty)
    }

    @Test("An update handed over just before the cancel, whose turn comes after it, isn't applied")
    func cancelledDropsHandedOver() async {
        let tasks = OwnedTasks<Key>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        var ticks = applied.ticks.makeAsyncIterator()
        let task = tasks.follow(.following, updates, log: .disabled) { applied.append($0) }
        continuation.yield(0)
        // The test runs again only once the task, on the main actor too, waits for the next update.
        await ticks.next()
        continuation.yield(1)
        tasks.cancel(.following)
        await task.value
        #expect(applied.values == [0])
    }

    @Test("Following again stops the follow before it")
    func replacingStops() async {
        let tasks = OwnedTasks<Key>()
        let (first, firstContinuation) = AsyncStream.makeStream(of: Int.self)
        let (second, secondContinuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        let replaced = tasks.follow(.following, first, log: .disabled) { applied.append($0) }
        firstContinuation.yield(1)
        let task = tasks.follow(.following, second, log: .disabled) { applied.append($0 * 10) }
        secondContinuation.yield(2)
        secondContinuation.finish()
        await replaced.value
        await task.value
        #expect(applied.values == [20])
    }

    @Test("A dropped update writes a debug entry under the log's category")
    func dropLogs() async {
        let sink = InMemoryLogSink()
        let log = Log(category: "app.screen", sink: sink, minimumLevel: .debug)
        let tasks = OwnedTasks<Key>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let task = tasks.follow(.following, updates, log: log) { _ in }
        continuation.yield(1)
        tasks.cancelAll()
        await task.value
        let entry = sink.entries.first
        #expect(sink.entries.count == 1)
        #expect(entry?.level == .debug)
        #expect(entry?.category == "app.screen")
        #expect(entry?.message == "An update came after following stopped: it's dropped")
    }
}
