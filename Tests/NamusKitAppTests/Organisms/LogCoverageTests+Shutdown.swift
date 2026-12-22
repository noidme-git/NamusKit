import Foundation
import NamusKitCore
import Testing
@testable import NamusKitApp

/// What a scene change while the app stops writes.
extension LogCoverageTests {
    @Test("A scene change while the app stops writes that the stopping modules aren't told")
    func sceneChangeWhileStopping() async throws {
        let heard = Gate()
        let release = Gate()
        let model = AppModel(
            modules: [module("a", sceneBody: { _ in
                heard.open()
                await release.waitIgnoringCancellation()
            })],
            clock: clock,
            log: log
        )
        await model.start()
        model.setActivity(.active, ofScene: scene)
        try await heard.wait()
        let shutdown = Task { await model.stop() }
        await until { model.phase == .stopping }
        model.setActivity(.background, ofScene: scene)
        release.open()
        await shutdown.value
        expectEntry(.debug, "app.scenes", "not telling the modules the app is background: they're stopping")
        expectNothingPersonal()
    }
}
