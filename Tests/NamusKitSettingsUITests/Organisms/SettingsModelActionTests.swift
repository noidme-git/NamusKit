import Foundation
import Testing
@testable import NamusKitSettingsUI

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SettingsModelActionTests {
    let world = World()

    @Test("Performing an action runs it once, and it isn't running after")
    func runs() async throws {
        let probe = ActionProbe()
        probe.finishOne()
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        try await model.perform(Keys.clearCache)
        #expect(probe.runs == 1)
        #expect(model.runningActions.isEmpty)
    }

    @Test("While an action runs, its key is running, and asking again doesn't run it twice")
    func onceAtATime() async throws {
        let probe = ActionProbe()
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        let first = Task { try await model.perform(Keys.clearCache) }
        var started = probe.started.makeAsyncIterator()
        _ = await started.next()
        #expect(model.runningActions == [Keys.clearCache])

        let second = Task {
            try await model.perform(Keys.clearCache)
            return probe.finishes
        }
        await world.waitForEntry(containing: "is running already; waiting for that run")
        #expect(probe.runs == 1)

        probe.finishOne()
        try await first.value
        // The second call returned only once the one run had finished.
        #expect(try await second.value == 1)
        #expect(model.runningActions.isEmpty)
        #expect(probe.runs == 1)
    }

    @Test("A call that waits on a run under way throws what the run throws")
    func waiterSeesFailure() async throws {
        let probe = ActionProbe(failing: ActionFailed())
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        let first = Task { try await model.perform(Keys.clearCache) }
        var started = probe.started.makeAsyncIterator()
        _ = await started.next()
        let second = Task { try await model.perform(Keys.clearCache) }
        await world.waitForEntry(containing: "is running already; waiting for that run")
        probe.finishOne()
        await #expect(throws: ActionFailed()) { try await first.value }
        await #expect(throws: ActionFailed()) { try await second.value }
        #expect(probe.runs == 1)
    }

    @Test("Cancelling the call that started a run cancels the action, and it stops running")
    func cancelled() async throws {
        let probe = ActionProbe()
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        let first = Task { try await model.perform(Keys.clearCache) }
        var started = probe.started.makeAsyncIterator()
        _ = await started.next()
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(model.runningActions.isEmpty)
        #expect(probe.finishes == 0)
    }

    @Test("An action that fails passes its error on, and stops running")
    func failure() async throws {
        let probe = ActionProbe(failing: ActionFailed())
        probe.finishOne()
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        await #expect(throws: ActionFailed()) { try await model.perform(Keys.clearCache) }
        #expect(model.runningActions.isEmpty)

        probe.finishOne()
        await #expect(throws: ActionFailed()) { try await model.perform(Keys.clearCache) }
        #expect(probe.runs == 2)
    }

    @Test("Only actions can be performed")
    func onlyActions() async {
        let model = world.model()
        await #expect(throws: SettingsError.unknownKey("nobody.has-this")) {
            try await model.perform("nobody.has-this")
        }
        await #expect(throws: SettingsError.notAnAction(Keys.help)) { try await model.perform(Keys.help) }
        await #expect(throws: SettingsError.notAnAction(Keys.typing)) { try await model.perform(Keys.typing) }
        await #expect(throws: SettingsError.notAnAction(Keys.version)) { try await model.perform(Keys.version) }
    }

    @Test("Performing an action changes no setting")
    func noChange() async throws {
        let model = world.model()
        try await model.perform(Keys.clearCache)
        #expect(world.store.load("settings." + Keys.clearCache.rawValue) == nil)
        #expect(model.value(for: Keys.clearCache) == nil)
    }
}
