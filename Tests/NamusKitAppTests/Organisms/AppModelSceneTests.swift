import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// The model works out the app's activity from all its scenes, and tells each running module of each change, once,
/// in order.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppModelSceneTests {
    let journal = Journal()
    let clock = ManualClock()
    let first = UUID()
    let second = UUID()

    func model(_ modules: [TestModule], timeouts: ModuleTimeouts = ModuleTimeouts()) -> AppModel {
        AppModel(modules: modules, timeouts: timeouts, clock: clock)
    }

    func module(
        _ id: ModuleID,
        needs: [Dependency] = [],
        body: @escaping @Sendable (any ModuleContext) async throws -> Void = { _ in },
        sceneBody: @escaping @Sendable (SceneActivity) async -> Void = { _ in }
    ) -> TestModule {
        TestModule(id: id, dependencies: needs, journal: journal, body: body, sceneBody: sceneBody)
    }

    @Test("Running modules hear each change of the app's activity, in start-up order")
    func delivery() async {
        let model = model([module("b", needs: [.module("a")]), module("a")])
        await model.start()
        await model.setActivity(.active, ofScene: first)
        await model.setActivity(.background, ofScene: first)
        #expect(model.sceneActivity == .background)
        #expect(journal.entries(startingWith: "scene") == [
            "scene a active", "scene b active", "scene a background", "scene b background"
        ])
    }

    @Test("The most active scene decides; a change that doesn't move it tells nobody")
    func severalScenes() async {
        let model = model([module("a")])
        await model.start()
        await model.setActivity(.active, ofScene: first)
        await model.setActivity(.inactive, ofScene: second, role: SceneRole("compose"))
        await model.setActivity(.background, ofScene: second)
        #expect(model.sceneActivity == .active)
        await model.setActivity(.background, ofScene: first)
        #expect(model.sceneActivity == .background)
        await model.setActivity(.inactive, ofScene: second)
        #expect(model.sceneActivity == .inactive)
        await model.removeScene(second)
        #expect(model.sceneActivity == .background)
        await model.removeScene(second)
        #expect(journal.entries(startingWith: "scene") == [
            "scene a active", "scene a background", "scene a inactive", "scene a background"
        ])
    }

    @Test("Modules that failed, or haven't started, aren't told")
    func onlyRunning() async {
        let model = model([module("broken") { _ in throw TestFailure.refused }, module("ok")])
        await model.setActivity(.active, ofScene: first)
        #expect(journal.entries(startingWith: "scene").isEmpty, "nothing runs yet")
        await model.start()
        await model.setActivity(.inactive, ofScene: first)
        #expect(journal.entries(startingWith: "scene") == ["scene ok inactive"])
    }

    @Test("A module starting after a change learns the activity from its context")
    func contextActivity() async {
        let seen = Box<SceneActivity>()
        let model = model([module("a") { context in seen.set(context.sceneActivity) }])
        await model.setActivity(.active, ofScene: first)
        await model.start()
        #expect(seen.current == .active)
    }

    @Test("A module slow to take a change is left behind at its limit, and the rest are told")
    func slowModule() async {
        let model = model(
            [module("slow", sceneBody: { _ in await Gate().waitIgnoringCancellation() }), module("next")],
            timeouts: ModuleTimeouts(sceneChange: .seconds(2))
        )
        await model.start()
        let change = Task { await model.setActivity(.active, ofScene: first) }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        await change.value
        #expect(journal.entries(startingWith: "scene") == ["scene slow active", "scene next active"])
    }

    @Test("Changes reach modules in the order they came, even while an earlier one is being delivered")
    func ordered() async {
        let gate = Gate()
        let model = model([module("a", sceneBody: { activity in
            if activity == .active { await gate.waitIgnoringCancellation() }
        })])
        await model.start()
        let one = Task { await model.setActivity(.active, ofScene: first) }
        await clock.waitForSleepers(count: 1)
        let two = Task { await model.setActivity(.background, ofScene: first) }
        await Task.yield()
        gate.open()
        await one.value
        await two.value
        #expect(journal.entries(startingWith: "scene") == ["scene a active", "scene a background"])
        #expect(model.sceneActivity == .background)
    }
}
