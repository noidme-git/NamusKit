import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSettingsUI

extension LogCoverageTests {
    // MARK: Actions

    @Test("The model logs running, finishing, failing and refusing actions")
    func actions() async throws {
        let probe = ActionProbe(failing: ActionFailed())
        probe.finishOne()
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        _ = try? await model.perform(Keys.clearCache)
        expectEntry(.info, "settings-ui", "Running storage.clear-cache")
        expectEntry(.error, "settings-ui", "storage.clear-cache failed: ActionFailed")

        _ = try? await model.perform("nobody.has-this")
        _ = try? await model.perform(Keys.typing)
        expectEntry(.warning, "settings-ui", "Refused to run nobody.has-this: no section has it")
        expectEntry(.warning, "settings-ui", "Refused to run privacy.typing: it isn't an action")

        let quiet = world.model()
        try await quiet.perform(Keys.clearCache)
        expectEntry(.info, "settings-ui", "Finished storage.clear-cache")
        expectNothingPersonal()
    }

    @Test("The model logs a second run asked for while the first runs")
    func actionAlreadyRunning() async throws {
        let probe = ActionProbe()
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        let first = Task { try await model.perform(Keys.clearCache) }
        var started = probe.started.makeAsyncIterator()
        _ = await started.next()
        let second = Task { try await model.perform(Keys.clearCache) }
        await world.waitForEntry(containing: "is running already")
        expectEntry(.debug, "settings-ui", "storage.clear-cache is running already; waiting for that run")
        probe.finishOne()
        try await first.value
        try await second.value
    }

    @Test("The model logs a cancelled action as a notice, not a failure")
    func actionCancelled() async throws {
        let probe = ActionProbe()
        let model = world.model(Sample.sections(clearCache: { try await probe.run() }))
        let first = Task { try await model.perform(Keys.clearCache) }
        var started = probe.started.makeAsyncIterator()
        _ = await started.next()
        first.cancel()
        _ = try? await first.value
        expectEntry(.notice, "settings-ui", "storage.clear-cache stopped: it was cancelled")
        #expect(world.sink.entries.contains { $0.level == .error } == false)
    }
}
