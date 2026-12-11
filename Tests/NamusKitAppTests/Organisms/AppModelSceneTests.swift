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
        needs: [ModuleDependency] = [],
        body: @escaping @Sendable (any ModuleContext) async throws -> Void = { _ in },
        sceneBody: @escaping @Sendable (SceneActivity) async -> Void = { _ in }
    ) -> TestModule {
        TestModule(id: id, dependencies: needs, journal: journal, body: body, sceneBody: sceneBody)
    }

    /// The scene entries in the journal, each change's as a set, since its modules hear it at the same time.
    func changes(_ count: Int, of modules: Int) -> [Set<String>] {
        let entries = journal.entries(startingWith: "scene")
        return stride(from: 0, to: min(entries.count, count * modules), by: modules).map { start in
            Set(entries[start..<min(entries.count, start + modules)])
        }
    }

    @Test("Running modules hear each change of the app's activity, recorded at once and delivered in order")
    func delivery() async {
        let model = model([module("b", needs: [.module("a")]), module("a")])
        await model.start()
        model.setActivity(.active, ofScene: first)
        #expect(model.sceneActivity == .active, "recorded when it's called")
        model.setActivity(.background, ofScene: first)
        #expect(model.sceneActivity == .background)
        await model.activityDeliveries()
        #expect(journal.entries(startingWith: "scene").count == 4)
        #expect(changes(2, of: 2) == [
            ["scene a active", "scene b active"], ["scene a background", "scene b background"]
        ])
    }

    @Test("The most active scene decides; a change that doesn't move it tells nobody")
    func severalScenes() async {
        let model = model([module("a")])
        await model.start()
        model.setActivity(.active, ofScene: first)
        model.setActivity(.inactive, ofScene: second, role: SceneRole("compose"))
        model.setActivity(.background, ofScene: second)
        #expect(model.sceneActivity == .active)
        model.setActivity(.background, ofScene: first)
        #expect(model.sceneActivity == .background)
        model.setActivity(.inactive, ofScene: second)
        #expect(model.sceneActivity == .inactive)
        model.removeScene(second)
        #expect(model.sceneActivity == .background)
        model.removeScene(second)
        await model.activityDeliveries()
        #expect(journal.entries(startingWith: "scene") == [
            "scene a active", "scene a background", "scene a inactive", "scene a background"
        ])
    }

    @Test("Modules that failed, or haven't started, aren't told")
    func onlyRunning() async {
        let model = model([module("broken") { _ in throw TestFailure.refused }, module("ok")])
        model.setActivity(.active, ofScene: first)
        await model.activityDeliveries()
        #expect(journal.entries(startingWith: "scene").isEmpty, "nothing runs yet")
        await model.start()
        model.setActivity(.inactive, ofScene: first)
        await model.activityDeliveries()
        #expect(journal.entries(startingWith: "scene") == ["scene ok inactive"])
    }

    @Test("A module starting after a change learns the activity from its context, and isn't told it again")
    func contextActivity() async {
        let seen = Box<SceneActivity>()
        let model = model([module("a") { context in seen.set(context.sceneActivity) }])
        model.setActivity(.active, ofScene: first)
        await model.start()
        await model.activityDeliveries()
        #expect(seen.current == .active)
        #expect(journal.entries(startingWith: "scene").isEmpty)
    }

    @Test("A module hears a change that came while it was starting, before the next module starts")
    func changeWhileStarting() async throws {
        let began = Gate()
        let gate = Gate()
        let model = model([
            module("a") { _ in
                began.open()
                try await gate.wait()
            },
            module("b")
        ])
        model.setActivity(.active, ofScene: first)
        let startup = Task { await model.start() }
        try await began.wait()
        model.setActivity(.background, ofScene: first)
        gate.open()
        await startup.value
        #expect(journal.entries.filter { $0.hasPrefix("scene ") || $0.hasPrefix("start ") } == [
            "start a", "scene a background", "start b"
        ])
    }

    @Test("A module slow to take a change is left behind at the limit, and the rest are told at the same time")
    func slowModule() async throws {
        let toldNext = Gate()
        let model = model(
            [
                module("slow", sceneBody: { _ in await Gate().waitIgnoringCancellation() }),
                module("next", sceneBody: { _ in toldNext.open() })
            ],
            timeouts: ModuleTimeouts(sceneChange: .seconds(2))
        )
        await model.start()
        model.setActivity(.active, ofScene: first)
        try await toldNext.wait()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        await model.activityDeliveries()
        #expect(Set(journal.entries(startingWith: "scene")) == ["scene slow active", "scene next active"])
    }

    @Test("Every module hears a change at once, and one limit bounds the whole delivery")
    func oneDeadline() async throws {
        let heard = [Gate(), Gate(), Gate()]
        let modules = heard.indices.map { index in
            module(ModuleID("slow\(index)"), sceneBody: { _ in
                heard[index].open()
                await Gate().waitIgnoringCancellation()
            })
        }
        let model = model(modules, timeouts: ModuleTimeouts(sceneChange: .seconds(2)))
        await model.start()
        model.setActivity(.active, ofScene: first)
        for gate in heard {
            try await gate.wait()
        }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        await model.activityDeliveries()
        #expect(model.stopwatch.elapsed == .seconds(2), "one limit for the change, not one for each module")
    }

    @Test("Changes reach modules in the order they came, even while an earlier one is being delivered")
    func ordered() async {
        let gate = Gate()
        let model = model([module("a", sceneBody: { activity in
            if activity == .active { await gate.waitIgnoringCancellation() }
        })])
        await model.start()
        model.setActivity(.active, ofScene: first)
        await clock.waitForSleepers(count: 1)
        model.setActivity(.background, ofScene: first)
        gate.open()
        await model.activityDeliveries()
        #expect(journal.entries(startingWith: "scene") == ["scene a active", "scene a background"])
        #expect(model.sceneActivity == .background)
    }
}
