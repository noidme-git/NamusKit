import Foundation
import NamusKitApp
import NamusKitCore
import NamusKitLanguage
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

/// The module that loads an app as the app starts: what it registers, and what a data wipe erases.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppHostModuleTests {
    @Test func itRegistersTheRenderersComponentsAndAWipeStep() throws {
        let module = AppHostModule(
            configuration: RendererConfiguration(adapters: try TestRegistrations.adapters(), clock: ManualClock())
        )
        var registry = Registry()
        module.register(into: &registry)
        let types = Set(Vocabulary(registry: registry).components.keys)
        #expect(types.isSuperset(of: StandardComponent.allCases.map(\.type)))
        #expect(types.contains("app.Tile"))
        #expect(registry.entries(of: DataWipe.Step.self).map(\.id) == ["renderer.state:renderer"])
    }

    @Test func eachModuleRegistersAWipeStepOfItsOwn() {
        var registry = Registry()
        for id: ModuleID in ["shop", "chat"] {
            AppHostModule(id: id, configuration: RendererConfiguration(clock: ManualClock())).register(into: &registry)
        }
        let ids = registry.entries(of: DataWipe.Step.self).map(\.id)
        #expect(ids == ["renderer.state:shop", "renderer.state:chat"])
    }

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

    /// A module keeping state in `kept`, with the key it keeps it under.
    func module(keeping kept: InMemoryKeyValueStore, log: Log = .disabled) -> (AppHostModule, String) {
        let module = AppHostModule(
            id: "shop",
            folder: "Namus",
            configuration: RendererConfiguration(keptState: kept, clock: ManualClock(), log: log)
        )
        return (module, PersistedState.key(forModule: "shop", folder: "Namus"))
    }

    @Test func aWipeWhileTheAppRunsLeavesNothingALaterWriteKeepsAgain() async throws {
        let kept = InMemoryKeyValueStore()
        let sink = InMemoryLogSink()
        let (module, key) = module(keeping: kept, log: TestRun.log(sink))
        let app = try await TestLoader.load(Self.keptProject.contents, adapters: try TestRegistrations.adapters())
        await module.app.load { () async throws(LanguageError) -> ValidatedApp in app }
        let runtime = module.app.runtime(for: app)
        runtime.appState.set(.integer(4), at: "count")
        runtime.appState.set(.string("pro"), at: "plan")
        #expect(kept.load(key) != nil)

        module.app.eraseKeptState()
        #expect(kept.load(key) == nil)
        #expect(runtime.appState.value(of: "count") == .integer(1))
        #expect(runtime.appState.value(of: "plan") == .string("free"))

        runtime.appState.set(.integer(2), at: "count")
        let nextRun = AppRuntime(app: app, configuration: module.app.configuration)
        #expect(nextRun.appState.value(of: "count") == .integer(2))
        #expect(nextRun.appState.value(of: "plan") == .string("free"))
        let infos = sink.entries.filter { $0.level == .info }.map { "\($0.category): \($0.message)" }
        #expect(infos.contains("renderer.state: Forgot the kept app state: 2 value(s) back to their initial ones"))
        #expect(infos.contains("renderer.host: Erased the kept app state, and reset it in 1 running app(s)"))
    }

    @Test func aWipeErasesTheKeptStateOnceLoaded() async throws {
        let kept = InMemoryKeyValueStore()
        let (module, key) = module(keeping: kept)
        let app = try await TestLoader.load(
            StateStoreTests.project.contents,
            adapters: try TestRegistrations.adapters()
        )
        await module.app.load { () async throws(LanguageError) -> ValidatedApp in app }
        kept.save(Data(#"{"count":2}"#.utf8), to: key)
        module.app.eraseKeptState()
        #expect(kept.load(key) == nil)
    }

    @Test func aWipeBeforeTheAppLoadsStillErasesTheKeptState() {
        let kept = InMemoryKeyValueStore()
        let (module, key) = module(keeping: kept)
        kept.save(Data(#"{"count":2}"#.utf8), to: key)
        module.app.eraseKeptState()
        #expect(kept.load(key) == nil)
    }

    @Test func aWipeAfterTheAppFailedToLoadStillErasesTheKeptState() async {
        let kept = InMemoryKeyValueStore()
        let (module, key) = module(keeping: kept)
        await module.app.load { () async throws(LanguageError) -> ValidatedApp in throw LanguageError.invalid([]) }
        kept.save(Data(#"{"count":2}"#.utf8), to: key)
        module.app.eraseKeptState()
        #expect(kept.load(key) == nil)
    }

    @Test func theRuntimeKeepsStateUnderTheModulesKey() async throws {
        let kept = InMemoryKeyValueStore()
        let (module, key) = module(keeping: kept)
        #expect(module.app.configuration.keptStateKey == key)
        let run = try await TestRun.start(StateStoreTests.project, keptState: kept, keptStateKey: key)
        run.runtime.appState.set(.integer(4), at: "count")
        #expect(kept.load(key) != nil)
    }

    @Test func tryingAgainOnlyLoadsAfterAFailure() async throws {
        let hosted = HostedApp(configuration: RendererConfiguration(clock: ManualClock()))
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
}

/// Counts load attempts.
actor Attempts {
    private(set) var count = 0
    func add() { count += 1 }
}
