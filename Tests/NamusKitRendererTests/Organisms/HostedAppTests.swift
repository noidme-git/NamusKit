import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

/// The hosted app owns its runs and the state they keep, on both paths: an app given ready, and one a module loads.
/// Its data wipe step, added through its public seam, erases that state and resets every run still drawn.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HostedAppTests {
    /// A project keeping two pieces of app state.
    static let keptProject = MiniProject.home(
        manifest: #"""
        "state": {
          "count": { "type": "integer", "initial": 1, "persist": true },
          "plan": { "type": "string", "initial": "free", "persist": true }
        }
        """#,
        body: #"{ "type": "Text", "props": { "text": { "string": "home.title" } } }"#
    )

    /// The app the kept project validates into.
    func keptApp() async throws -> ValidatedApp {
        try await TestLoader.load(Self.keptProject.contents, adapters: try TestRegistrations.adapters())
    }

    /// Runs every wipe step `registry` holds, as an app's data wipe does.
    func wipe(_ registry: Registry) async -> DataWipe.Report {
        let wipe = DataWipe(
            steps: registry.entries(of: DataWipe.Step.self),
            journal: InMemoryKeyValueStore(),
            clock: ManualClock()
        )
        return await wipe.run()
    }

    @Test func aWipeThroughTheStepOfAnAppGivenReadyLeavesNothingALaterWriteKeepsAgain() async throws {
        let kept = InMemoryKeyValueStore()
        let app = try await keptApp()
        let hosted = HostedApp(app: app, configuration: RendererConfiguration(keptState: kept, clock: ManualClock()))
        var registry = Registry()
        hosted.register(into: &registry)
        let runtime = hosted.runtime(for: app)
        runtime.appState.set(.integer(4), at: "count")
        runtime.appState.set(.string("pro"), at: "plan")
        runtime.appState.saveKept()
        let key = PersistedState.key(forApp: app.manifest.id)
        #expect(kept.load(key) != nil)

        #expect(await wipe(registry).isComplete)
        #expect(kept.load(key) == nil)
        #expect(runtime.appState.value(of: "count") == .integer(1))
        #expect(runtime.appState.value(of: "plan") == .string("free"))

        // The ended run is closed: a write it takes after the wipe is never kept.
        runtime.appState.set(.integer(2), at: "count")
        runtime.appState.saveKept()
        #expect(kept.load(key) == nil)
        let nextRun = hosted.runtime(for: app)
        #expect(nextRun.appState.value(of: "count") == .integer(1))
        #expect(nextRun.appState.value(of: "plan") == .string("free"))
    }

    /// A screen torn down after a wipe can't keep state from before it: its `disappear` list, which writes a kept key,
    /// doesn't start in the ended run, and no save lands once the delay has passed.
    @Test func aDisappearListAfterAWipeKeepsNothing() async throws {
        let kept = InMemoryKeyValueStore()
        let clock = ManualClock()
        let project = MiniProject.home(
            manifest: #""state": { "count": { "type": "integer", "initial": 1, "persist": true } }"#,
            extra: #""on": { "disappear": [ { "do": "state.set", "path": "app.count", "value": 9 } ] },"#,
            body: #"{ "type": "Spacer" }"#
        )
        let app = try await TestLoader.load(project.contents, adapters: try TestRegistrations.adapters())
        let hosted = HostedApp(app: app, configuration: RendererConfiguration(keptState: kept, clock: clock))
        let runtime = hosted.runtime(for: app)
        let root = try #require(runtime.navigation.roots[NavigationModel.stackID])
        let session = try #require(runtime.prepare(root))
        runtime.appState.set(.integer(4), at: "count")
        let save = try #require(runtime.appState.pendingSave)

        hosted.eraseKeptState()
        let disappear = runtime.runner.start(.disappear, of: session)
        await disappear?.value
        clock.advance(by: RendererLimits.standard.keptStateDelay * 2)
        // The save the write started has ended, so nothing can land after the checks below.
        await save.value

        #expect(disappear == nil)
        #expect(runtime.appState.pendingSave == nil)
        #expect(kept.load(PersistedState.key(forApp: app.manifest.id)) == nil)
        #expect(runtime.appState.value(of: "count") == .integer(1))
    }

    @Test func itsStepIsNamedAfterTheKeyItsStateIsKeptUnder() async throws {
        let app = try await keptApp()
        var registry = Registry()
        HostedApp(app: app, configuration: RendererConfiguration(clock: ManualClock())).register(into: &registry)
        let chosen = RendererConfiguration(keptStateKey: "preferences.app", clock: ManualClock())
        HostedApp(app: app, configuration: chosen).register(into: &registry)
        let ids = registry.entries(of: DataWipe.Step.self).map(\.id)
        #expect(ids == ["renderer:\(PersistedState.key(forApp: app.manifest.id))", "renderer:preferences.app"])
    }

    @Test func aRunKeepsItsStateWhereItsHostedAppSays() async throws {
        let kept = InMemoryKeyValueStore()
        let app = try await keptApp()
        let configuration = RendererConfiguration(
            keptState: kept,
            keptStateKey: "preferences.app",
            clock: ManualClock()
        )
        let hosted = HostedApp(app: app, configuration: configuration)
        #expect(hosted.configuration.keptStateKey == "preferences.app")
        let runtime = hosted.runtime(for: app)
        runtime.appState.set(.integer(4), at: "count")
        runtime.appState.saveKept()
        #expect(kept.load("preferences.app") != nil)
        #expect(kept.load(PersistedState.key(forApp: app.manifest.id)) == nil)
    }

    @Test func anAppGivenReadyIsReadyAtOnceAndNeverLoadsAgain() async throws {
        let hosted = HostedApp(app: try await keptApp(), configuration: RendererConfiguration(clock: ManualClock()))
        guard case .ready(_, let attempt) = hosted.phase else {
            Issue.record("An app given ready isn't ready")
            return
        }
        #expect(attempt == 1)
        #expect(hosted.retry() == nil)
    }

    @Test func tryingAgainOnlyLoadsAfterAFailure() async throws {
        let hosted = HostedApp(
            configuration: RendererConfiguration(clock: ManualClock()),
            defaultKeptStateKey: "renderer.state.test"
        )
        let attempts = Attempts()
        #expect(hosted.retry() == nil)
        await hosted.load { () async throws(LanguageError) -> ValidatedApp in
            await attempts.add()
            throw LanguageError.invalid([])
        }
        let task = try #require(hosted.retry())
        await task.value
        #expect(await attempts.count == 2)
    }

    /// A wipe starts the app over: the run drawn ends, its screens stop, a list still running is cancelled before its
    /// `then` can write, and the hosts get a fresh run.
    @Test func aWipeEndsEveryRunAndStartsTheAppOver() async throws {
        let run = try await TestRun.start(ActionsFixture.project, allowing: ActionsFixture.everything)
        let session = try await run.top()
        await run.recorder.hold("note.save")
        let button = try #require(try run.resolve(["children", "1"], in: session)).0
        let task = try #require(run.start("tap", on: button, in: session))
        await run.recorder.waitUntilHeld(1)

        run.hosted.eraseKeptState()
        #expect(run.runtime.isEnded)
        #expect(session.isStopped)
        guard case .ready(_, let attempt) = run.hosted.phase else {
            Issue.record("The app isn't ready after the wipe")
            return
        }
        #expect(attempt == 2)
        await task.value
        await run.recorder.release()
        #expect(session.store.value(of: "saved") == .integer(0))
        run.runtime.start()
        #expect(!run.runtime.isRunning)
    }

    /// A double tap on Try Again: the first tap is loading before it returns, so the second starts nothing.
    @Test func aSecondTryWhileTheFirstLoadsStartsNothing() async throws {
        let hosted = HostedApp(
            configuration: RendererConfiguration(clock: ManualClock()),
            defaultKeptStateKey: "renderer.state.test"
        )
        let attempts = Attempts()
        await hosted.load { () async throws(LanguageError) -> ValidatedApp in
            await attempts.add()
            throw LanguageError.invalid([])
        }
        let first = try #require(hosted.retry())
        guard case .loading = hosted.phase else {
            Issue.record("Trying again didn't start loading at once")
            return
        }
        #expect(hosted.retry() == nil)
        await first.value
        #expect(await attempts.count == 2)
    }
}

/// Counts load attempts.
actor Attempts {
    private(set) var count = 0
    func add() { count += 1 }
}
