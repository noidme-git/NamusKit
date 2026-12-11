import Foundation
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
        #expect(registry.entries(of: DataWipe.Step.self).map(\.id) == ["renderer.state"])
    }

    /// A module keeping state in `kept`, with the key it keeps it under.
    func module(keeping kept: InMemoryKeyValueStore) -> (AppHostModule, String) {
        let module = AppHostModule(
            id: "shop",
            folder: "Namus",
            configuration: RendererConfiguration(keptState: kept, clock: ManualClock())
        )
        return (module, PersistedState.key(forModule: "shop", folder: "Namus"))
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
