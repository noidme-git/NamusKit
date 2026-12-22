import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// A module whose start ignores its cancellation and ends after its time limit: the app doesn't count it running, so
/// it's stopped once its start ends, and a retry waits for that stop.
extension AppModelStartTests {
    @Test("A module whose start ends after its limit, having ignored its cancellation, is stopped once it ends")
    func lateStartIsStopped() async throws {
        let gate = Gate()
        let stopped = Gate()
        let model = model(
            [module("stubborn", body: { _ in await gate.waitIgnoringCancellation() }, stopBody: { stopped.open() })],
            timeouts: ModuleTimeouts(start: .seconds(1))
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await startup.value
        #expect(journal.entries(startingWith: "stop").isEmpty, "not stopped while its start runs on")
        gate.open()
        try await stopped.wait()
        #expect(journal.entries(startingWith: "stop") == ["stop stubborn"])
        #expect(model.failures == [ModuleFailure(module: "stubborn", reason: .timedOut(after: .seconds(1)))])
    }

    @Test("A retry waits for the stop of a module whose start ended late, then starts it again")
    func retryWaitsForTheLateStop() async throws {
        let gate = Gate()
        let stopBegan = Gate()
        let stopRelease = Gate()
        let attempts = Box<Int>(0)
        let model = model(
            [module("stubborn", body: { _ in
                let attempt = (attempts.current ?? 0) + 1
                attempts.set(attempt)
                if attempt == 1 {
                    await gate.waitIgnoringCancellation()
                }
            }, stopBody: {
                stopBegan.open()
                await stopRelease.waitIgnoringCancellation()
            })],
            requiredModules: ["stubborn"],
            timeouts: ModuleTimeouts(start: .seconds(1))
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await startup.value
        gate.open()
        try await stopBegan.wait()

        let retry = Task { await model.start() }
        await until { model.progress.currentModule == "stubborn" }
        #expect(model.statuses["stubborn"] == .waiting, "the retry waits for the stop under way")
        stopRelease.open()
        await retry.value
        #expect(journal.entries(startingWith: "start") + journal.entries(startingWith: "stop") == [
            "start stubborn", "start stubborn", "stop stubborn"
        ])
        #expect(journal.entries.last == "start stubborn", "started again once the stop ended")
        #expect(model.statuses["stubborn"]?.isStarted == true)
    }
}
