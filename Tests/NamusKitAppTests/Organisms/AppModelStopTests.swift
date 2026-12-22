import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// The app model stops what started, in reverse, within time limits, and can start again.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppModelStopTests: ModuleTesting {
    let journal = Journal()
    let clock = ManualClock()

    // MARK: Stopping

    @Test("Stopping stops what started, in reverse, and leaves failures as they were")
    func stops() async {
        let model = model([
            module("a"),
            module("b", needs: [.module("a")]),
            module("broken") { _ in throw TestFailure.refused },
            module("c", needs: [.module("b")])
        ])
        await model.start()
        await model.stop()
        #expect(journal.entries(startingWith: "stop") == ["stop c", "stop b", "stop a"])
        #expect(model.phase == .stopped)
        #expect(model.statuses["a"] == .stopped)
        #expect(model.statuses["broken"] == .failed(ModuleFailure(module: "broken", reason: .threw)))
        await model.stop()
        #expect(journal.entries(startingWith: "stop").count == 3, "stopping again does nothing")
    }

    @Test("A module still stopping at its limit is left behind, and the others stop")
    func stopTimeout() async {
        let model = model(
            [module("a"), module("stuck", stopBody: { await Gate().waitIgnoringCancellation() })],
            timeouts: ModuleTimeouts(stop: .seconds(3))
        )
        await model.start()
        let shutdown = Task { await model.stop() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3))
        await shutdown.value
        #expect(journal.entries(startingWith: "stop") == ["stop stuck", "stop a"])
        #expect(model.statuses["stuck"] == .stopped)
        #expect(model.phase == .stopped)
    }

    @Test("Stopping waits for an activity change under way before it stops a module, and delivers none after")
    func stopWaitsForAnActivityChange() async throws {
        let heard = Gate()
        let release = Gate()
        let scene = UUID()
        let model = model([TestModule(id: "a", journal: journal, sceneBody: { _ in
            heard.open()
            await release.waitIgnoringCancellation()
        })])
        await model.start()
        model.setActivity(.active, ofScene: scene)
        try await heard.wait()

        let shutdown = Task { await model.stop() }
        await until { model.phase == .stopping }
        #expect(model.statuses["a"]?.isStarted == true, "not stopped while it takes in the change")
        model.setActivity(.background, ofScene: scene)
        release.open()
        await shutdown.value
        #expect(journal.entries(startingWith: "scene") + journal.entries(startingWith: "stop") == [
            "scene a active", "stop a"
        ])
        #expect(model.phase == .stopped)
    }

    @Test("Stopping during start-up cancels the module starting, leaves the rest waiting, and stops what started")
    func stopDuringStartup() async throws {
        let began = Gate()
        let model = model([
            module("first"),
            module("second") { _ in
                began.open()
                try await Gate().wait()
            },
            module("third")
        ])
        let startup = Task { await model.start() }
        try await began.wait()
        await model.stop()
        await startup.value
        #expect(model.statuses["second"] == .failed(ModuleFailure(module: "second", reason: .cancelled)))
        #expect(model.statuses["third"] == .waiting)
        #expect(model.statuses["first"] == .stopped)
        #expect(model.phase == .stopped)
    }

    @Test("Two stops during start-up stop each started module once")
    func concurrentStopsDuringStartup() async throws {
        let began = Gate()
        let model = model([
            module("first"),
            module("second"),
            module("gated") { _ in
                began.open()
                try await Gate().wait()
            }
        ])
        let startup = Task { await model.start() }
        try await began.wait()
        let one = Task { await model.stop() }
        let two = Task { await model.stop() }
        await one.value
        await two.value
        await startup.value
        #expect(journal.entries(startingWith: "stop") == ["stop second", "stop first"])
        #expect(model.phase == .stopped)
    }

    @Test("A stop while another runs waits for it, and stops nothing twice")
    func concurrentStopsWhileRunning() async {
        let gate = Gate()
        let model = model([module("a"), module("b", stopBody: { await gate.waitIgnoringCancellation() })])
        await model.start()
        let one = Task { await model.stop() }
        await clock.waitForSleepers(count: 1)
        let two = Task { await model.stop() }
        gate.open()
        await one.value
        await two.value
        #expect(journal.entries(startingWith: "stop") == ["stop b", "stop a"])
    }

    @Test("A module whose start ends late while the app stops is stopped before the stop returns")
    func stopWaitsForALateStartThatEndsMeanwhile() async throws {
        let startBegan = Gate()
        let lateStart = Gate()
        let stopBegan = Gate()
        let stopRelease = Gate()
        let lateStopBegan = Gate()
        let lateStopRelease = Gate()
        let journal = journal
        let model = model(
            [
                module("store", stopBody: {
                    stopBegan.open()
                    await stopRelease.waitIgnoringCancellation()
                }),
                module("stubborn", needs: [.module("store")], body: { _ in
                    startBegan.open()
                    await lateStart.waitIgnoringCancellation()
                }, stopBody: {
                    lateStopBegan.open()
                    await lateStopRelease.waitIgnoringCancellation()
                    journal.record("stopped stubborn")
                })
            ],
            timeouts: ModuleTimeouts(start: .seconds(1))
        )
        let startup = Task { await model.start() }
        try await startBegan.wait()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await startup.value

        let shutdown = Task {
            await model.stop()
            journal.record("stopped app")
        }
        try await stopBegan.wait()
        lateStart.open()
        try await lateStopBegan.wait()
        stopRelease.open()
        await until { model.statuses["store"] == .stopped }
        #expect(model.phase == .stopping, "still waiting for the late stop")
        lateStopRelease.open()
        await shutdown.value
        #expect(journal.entries.suffix(2) == ["stopped stubborn", "stopped app"])
        #expect(model.phase == .stopped)
    }

    @Test("Starting after a stop starts everything again")
    func restart() async {
        let model = model([module("a"), module("b")])
        await model.start()
        await model.stop()
        await model.start()
        #expect(model.phase == .running)
        #expect(journal.entries(startingWith: "start") == ["start a", "start b", "start a", "start b"])
    }

    @Test("Stopping before starting does nothing")
    func stopIdle() async {
        let model = model([module("a")])
        await model.stop()
        #expect(model.phase == .idle)
        #expect(journal.entries(startingWith: "stop").isEmpty)
    }
}
