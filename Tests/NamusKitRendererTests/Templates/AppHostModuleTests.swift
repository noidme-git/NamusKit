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

    @Test func aWipeErasesTheKeptState() async throws {
        let kept = InMemoryKeyValueStore()
        let configuration = RendererConfiguration(keptState: kept, clock: ManualClock())
        let hosted = HostedApp(configuration: configuration)
        let app = try await TestLoader.load(
            StateStoreTests.project.contents,
            adapters: try TestRegistrations.adapters()
        )
        await hosted.load { () async throws(LanguageError) -> ValidatedApp in app }
        let key = AppRuntime.keptStateKey(for: app)
        kept.save(Data(#"{"count":2}"#.utf8), to: key)
        hosted.eraseKeptState()
        #expect(kept.load(key) == nil)
    }

    @Test func tryingAgainOnlyLoadsAfterAFailure() async throws {
        let hosted = HostedApp(configuration: RendererConfiguration(clock: ManualClock()))
        let attempts = Attempts()
        await hosted.load { () async throws(LanguageError) -> ValidatedApp in
            await attempts.add()
            throw LanguageError.invalid([])
        }
        hosted.retry()
        var count = 0
        for _ in 0..<10_000 where count < 2 {
            count = await attempts.count
            await Task.yield()
        }
        #expect(count == 2)
    }
}

/// Counts load attempts.
actor Attempts {
    private(set) var count = 0
    func add() { count += 1 }
}
