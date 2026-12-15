import Foundation
import NamusKitLanguage
import NamusKitRenderer
import NamusKitRendererTesting
import NamusKitTesting
import Testing

/// An outline waits for its screen's sources to first report, and no longer than the renderer waits for a load: a
/// loader that never reports can't keep a test or a tool waiting, and cancelling the wait ends it at once.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RenderTreeWaitTests {
    /// The inbox's conversations never report: their stream stays open with nothing in it.
    static let silent: [QualifiedName: [DataSourceState]] = ["chat.conversations": []]

    /// The value `task` returns, or nil once the waiting task is cancelled first, as the suite's time limit cancels
    /// it: awaiting a task's value alone would hang a test whose task never ends.
    static func value<Output: Sendable>(of task: Task<Output, Never>) async -> Output? {
        let (values, send) = AsyncStream<Output>.makeStream()
        let watcher = Task {
            send.yield(await task.value)
            send.finish()
        }
        defer { watcher.cancel() }
        for await value in values {
            return value
        }
        return nil
    }

    /// Once the load time, a minute, passes on the app's clock, the outline comes back with the source still
    /// loading, as the renderer draws it then.
    @Test func anOutlineWaitsForItsSourcesAtMostTheLoadTime() async throws {
        let clock = ManualClock(startDate: ChatContent.sentDate)
        let tree = try await ExampleRun.tree(of: "chat", data: Self.silent, clock: clock)
        let outline = Task { await tree.outline(of: "inbox") }
        // The app's clock ticks, and the outline's wait is timed.
        await clock.waitForSleepers(count: 2)
        #expect(clock.sleeperCount == 2)

        clock.advance(by: RendererLimits.standard.loadTimeout)
        let drawn = try #require(await Self.value(of: outline))
        #expect(drawn.contains("phase=loading"), "\(drawn)")
    }

    /// Cancelling an outline ends its wait at once, however long its clock would have run, and it's drawn as the
    /// screen is then.
    @Test func cancellingAnOutlineEndsItsWaitAtOnce() async throws {
        let tree = try await ExampleRun.tree(of: "chat", data: Self.silent)
        let outline = Task { await tree.outline(of: "inbox") }
        outline.cancel()
        let drawn = try #require(await Self.value(of: outline))
        #expect(drawn.contains("phase=loading"), "\(drawn)")
    }

    /// A wait for a screen's sources to first report, as every tool's and test's goes, ends at once when its task is
    /// cancelled, though a source never reported.
    @Test func aWaitForTheFirstReportsEndsOnceItsTaskIsCancelled() async throws {
        let tree = try await ExampleRun.tree(of: "chat", data: Self.silent)
        let session = try #require(tree.runtime.prepare(ScreenInstance(screen: "inbox")))
        let settling = Task { await session.settled() }
        settling.cancel()
        #expect(await Self.value(of: settling) != nil)
    }
}
