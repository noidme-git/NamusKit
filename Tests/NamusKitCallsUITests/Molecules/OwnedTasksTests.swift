import Foundation
import NamusKitCore
import Testing
@testable import NamusKitCallsUI

/// Following a stream until stopped. Each test runs on the main actor, where the follow task runs too, so the task
/// gets its turn only when the test awaits: what the stream holds as the task is cancelled is set by hand, with no
/// waiting on timing.
@MainActor
@Suite("A model's tasks: following a stream", .timeLimit(.minutes(1)))
struct OwnedTasksTests {
    enum Job: Hashable, Sendable {
        case following
    }

    /// What a follow applied, in order.
    @MainActor
    final class Applied {
        var values: [Int] = []
    }

    @Test("Updates are applied in order until the stream ends")
    func appliesInOrder() async {
        let tasks = OwnedTasks<Job>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        let task = tasks.follow(.following, updates, log: .disabled) { applied.values.append($0) }
        continuation.yield(1)
        continuation.yield(2)
        continuation.finish()
        await task.value
        #expect(applied.values == [1, 2])
    }

    @Test("A cancelled follow applies nothing, not even what the stream had buffered")
    func cancelledDropsBuffered() async {
        let tasks = OwnedTasks<Job>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        let task = tasks.follow(.following, updates, log: .disabled) { applied.values.append($0) }
        // The task hasn't had a turn: the update waits in the stream's buffer as the job is cancelled.
        continuation.yield(1)
        tasks.cancel(.following)
        continuation.yield(2)
        continuation.finish()
        await task.value
        #expect(applied.values.isEmpty)
    }

    @Test("An update handed over just before the cancel, whose turn comes after it, isn't applied")
    func cancelledDropsHandedOver() async {
        let tasks = OwnedTasks<Job>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        let task = tasks.follow(.following, updates, log: .disabled) { applied.values.append($0) }
        continuation.yield(0)
        // Once 0 is applied, the task waits for the next update on the stream.
        #expect(await eventually { applied.values == [0] })
        continuation.yield(1)
        tasks.cancel(.following)
        await task.value
        #expect(applied.values == [0])
    }

    @Test("Following again stops the follow before it")
    func replacingStops() async {
        let tasks = OwnedTasks<Job>()
        let (first, firstContinuation) = AsyncStream.makeStream(of: Int.self)
        let (second, secondContinuation) = AsyncStream.makeStream(of: Int.self)
        let applied = Applied()
        let replaced = tasks.follow(.following, first, log: .disabled) { applied.values.append($0) }
        firstContinuation.yield(1)
        let task = tasks.follow(.following, second, log: .disabled) { applied.values.append($0 * 10) }
        secondContinuation.yield(2)
        secondContinuation.finish()
        await replaced.value
        await task.value
        #expect(applied.values == [20])
    }

    @Test("A dropped update writes a debug entry under the log's category")
    func dropLogs() async {
        let sink = InMemoryLogSink()
        let log = Log(category: "calls-ui.screen", sink: sink, minimumLevel: .debug)
        let tasks = OwnedTasks<Job>()
        let (updates, continuation) = AsyncStream.makeStream(of: Int.self)
        let task = tasks.follow(.following, updates, log: log) { _ in }
        continuation.yield(1)
        tasks.cancelAll()
        await task.value
        let entry = sink.entries.first
        #expect(sink.entries.count == 1)
        #expect(entry?.level == .debug)
        #expect(entry?.category == "calls-ui.screen")
        #expect(entry?.message == "An update came after following stopped: it's dropped")
    }
}
