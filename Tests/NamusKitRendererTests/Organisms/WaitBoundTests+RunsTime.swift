import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

/// A wait in a run ends by the time its run has left, whatever its own time limit: a run its time ends says so, and a
/// time limit no wait in a run can reach is noted as the runtime is made.
extension WaitBoundTests {
    // MARK: Waits a run's time cuts

    /// The renderer's own Try Again is a run of its own: when the run's 4 seconds pass before the reload's 7, the
    /// reload is cancelled and the run ends there, saying so once in the log, naming the bound it reached, and on the
    /// screen, as a run an action started does, so the tap never ends in silence.
    @Test func tryAgainItsRunsTimeCutsSaysSo() async throws {
        let held = Held()
        defer { held.release() }
        let (run, session, _) = try await Self.start(held, timePerRun: .seconds(4))
        let task = try #require(run.runtime.runner.retry("items", in: session))
        await held.data.reloads.waitForArrivals(1)
        await run.clock.waitForSleepers(count: 2)
        #expect(run.clock.nextDeadline.map { run.clock.now.duration(to: $0) } == .seconds(4))

        run.clock.advance(by: .seconds(4))
        #expect(await run.ended(task))
        let ended = run.entries("renderer.actions").filter { $0.message.hasPrefix("Ended a run") }
        #expect(ended.map(\.level) == [.warning])
        #expect(ended.map(\.message) == ["Ended a run at timePerRun: it took the 4.0 seconds one run may take"])
        #expect(session.notice == .failed)
    }

    /// A Try Again whose reload ends in time ends quietly, its run within its time.
    @Test func tryAgainWithinItsRunsTimeEndsQuietly() async throws {
        let held = Held()
        defer { held.release() }
        let (run, session, _) = try await Self.start(held, timePerRun: .seconds(4))
        let task = try #require(run.runtime.runner.retry("items", in: session))
        await held.data.reloads.waitForArrivals(1)
        await run.clock.waitForSleepers(count: 2)
        run.clock.advance(by: .milliseconds(3_999))
        held.data.reloads.answer(())
        #expect(await run.ended(task))
        #expect(!run.entries("renderer.actions").contains { $0.message.hasPrefix("Ended a run") })
        #expect(session.notice == nil)
    }

    /// A run's time and the time limits ``start(_:presented:timePerRun:)`` sets, from the longest down: the load time
    /// at 7 seconds, the standard capability timeout at 5, the endpoint `wait.save`'s at 3 and `purchase.buy`'s at 2.
    /// The rest wait on the person and have none.
    nonisolated static let timesPerRun: [(Duration, [String])] = {
        let limits = ["capabilityTimeout, 5.0 seconds", "loadTimeout, 7.0 seconds"]
        let endpoint = "The endpoint wait.save's timeout, 3.0 seconds"
        let capability = "The capability purchase.buy's timeout, 2.0 seconds"
        return [
            (.seconds(7), []),
            (.seconds(3), limits),
            (.seconds(2), limits + [endpoint]),
            (.seconds(1), limits + [endpoint, capability])
        ]
    }()

    /// A time limit longer than a run's time is one no wait in a run reaches, as the run's end cuts the wait first:
    /// the runtime notes each once, as it's made, at warning, the limits' own, an endpoint's and a capability's the
    /// app calls. One as long as the run's time is reached, and isn't noted, nor is a wait on the person, which has
    /// no time limit.
    @Test(arguments: timesPerRun)
    func aTimeLimitLongerThanARunIsNotedAsTheRuntimeIsMade(timePerRun: Duration, longer: [String]) async throws {
        let held = Held()
        defer { held.release() }
        let (run, _, _) = try await Self.start(held, timePerRun: timePerRun)
        let noted = run.entries("renderer").filter { $0.message.contains("is longer than timePerRun") }
        #expect(noted.allSatisfy { $0.level == .warning })
        let consequence = "is longer than timePerRun, \(timePerRun): a run's end cuts such a wait first, as cancelled"
        #expect(noted.map(\.message) == longer.map { "\($0), \(consequence)" })
    }
}
