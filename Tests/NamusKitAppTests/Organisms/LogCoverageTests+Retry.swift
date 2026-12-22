import Foundation
import NamusKitCore
import Testing
@testable import NamusKitApp

/// What a retry, a module catching up on an activity change it missed while starting, and a start that ends after its
/// limit write.
extension LogCoverageTests {
    @Test("A module that started while the app's activity changed writes that it catches up")
    func catchUp() async throws {
        let began = Gate()
        let gate = Gate()
        let model = AppModel(
            modules: [module("late") { _ in
                began.open()
                try await gate.wait()
            }],
            clock: clock,
            log: log
        )
        let startup = Task { await model.start() }
        try await began.wait()
        model.setActivity(.active, ofScene: scene)
        gate.open()
        await startup.value
        expectEntry(.debug, "app.scenes", "late started while the app became active")
        expectEntry(.debug, "app.scenes", "told late the app is active")
        expectNothingPersonal()
    }

    @Test("A retry writes that it began at info, apart from the first start-up")
    func retry() async {
        let attempts = Box<Int>(0)
        let model = AppModel(
            modules: [module("flaky") { _ in
                let attempt = (attempts.current ?? 0) + 1
                attempts.set(attempt)
                if attempt == 1 { throw TestFailure.refused }
            }],
            clock: clock,
            log: log
        )
        await model.start()
        await model.start()
        expectEntry(.info, "app.lifecycle", "start-up began: 1 of 1 modules to start")
        expectEntry(.info, "app.lifecycle", "retry began: 1 of 1 modules to start")
        expectNothingPersonal()
    }

    @Test("A start that ends after its limit writes that the module is stopped, and a retry that it waits for that")
    func lateStart() async throws {
        let gate = Gate()
        let stopped = Gate()
        let attempts = Box<Int>(0)
        let model = AppModel(
            modules: [module("stubborn", body: { _ in
                let attempt = (attempts.current ?? 0) + 1
                attempts.set(attempt)
                if attempt == 1 { await gate.waitIgnoringCancellation() }
            }, stopBody: { stopped.open() })],
            timeouts: ModuleTimeouts(start: .seconds(1)),
            clock: clock,
            log: log
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await startup.value
        gate.open()
        try await stopped.wait()
        await model.start()
        expectEntry(.warning, "app.lifecycle", "stubborn started after its time limit, and is stopped")
        expectEntry(.debug, "app.lifecycle", "waiting for stubborn to stop after its late start before starting it")
        expectNothingPersonal()
    }

    @Test("A shutdown writes that it waits for the stop after a late start")
    func shutdownAfterALateStart() async throws {
        let gate = Gate()
        let stopped = Gate()
        let model = AppModel(
            modules: [module("stubborn", body: { _ in
                await gate.waitIgnoringCancellation()
            }, stopBody: { stopped.open() })],
            timeouts: ModuleTimeouts(start: .seconds(1)),
            clock: clock,
            log: log
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await startup.value
        gate.open()
        try await stopped.wait()
        await model.stop()
        expectEntry(.debug, "app.lifecycle", "waiting for stubborn to stop after its late start before the app stops")
        expectNothingPersonal()
    }
}
