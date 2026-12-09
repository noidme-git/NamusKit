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
        tasks.run(.first, replaced)
        tasks.run(.second, other)
        tasks.run(.first, waitingTask())
        #expect(replaced.isCancelled)
        #expect(!other.isCancelled)
        #expect(tasks.isRunning(.first))
        tasks.cancelAll()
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
        #expect(!tasks.isRunning(.first))
        #expect(!second.isCancelled)
        tasks.cancelAll()
        #expect(second.isCancelled)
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
