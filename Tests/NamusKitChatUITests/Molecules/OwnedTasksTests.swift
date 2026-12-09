import Testing
@testable import NamusKitChatUI

/// A model's own tasks: one per job, the one replaced cancelled, and every one cancelled when they're let go.
struct OwnedTasksTests {
    enum Job: Hashable, Sendable {
        case first, second
    }

    /// A task that waits until it's cancelled.
    func waitingTask() -> Task<Void, Never> {
        Task {
            while !Task.isCancelled {
                await Task.yield()
            }
        }
    }

    @Test("Starting a job's task cancels the one it replaces, and leaves other jobs' alone")
    func replaces() {
        let tasks = OwnedTasks<Job>()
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
    }

    @Test("Cancelling a job cancels its task alone")
    func cancelsOne() {
        let tasks = OwnedTasks<Job>()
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

    @Test("A finished job's task is forgotten, not cancelled, and nothing cancels it later")
    func finishForgets() {
        let tasks = OwnedTasks<Job>()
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
            let tasks = OwnedTasks<Job>()
            tasks.run(.first, first)
            tasks.run(.second, second)
        }
        #expect(first.isCancelled)
        #expect(second.isCancelled)
    }
}
