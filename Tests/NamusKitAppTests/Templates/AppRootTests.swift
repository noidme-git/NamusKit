import NamusKitCore
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitApp

/// The root shows progress while the app starts, under the app's mark where it gives one, the content once it runs,
/// and a failure screen when it can't be used, writing which under "app.root".
@MainActor
struct AppRootTests {
    @Test("Each phase shows its screen; a blocking failure shows the failure screen with a way to try again")
    func screens() {
        #expect(RootScreen(phase: .idle, hasBlockingFailures: false) == .progress)
        #expect(RootScreen(phase: .starting, hasBlockingFailures: true) == .progress)
        #expect(RootScreen(phase: .running, hasBlockingFailures: false) == .content)
        #expect(RootScreen(phase: .running, hasBlockingFailures: true) == .failure(canRetry: true))
        #expect(RootScreen(phase: .stopping, hasBlockingFailures: false) == .content)
        #expect(RootScreen(phase: .stopped, hasBlockingFailures: true) == .failure(canRetry: true))
        #expect(RootScreen(phase: .misconfigured(.unknownRoute), hasBlockingFailures: false)
            == .failure(canRetry: false))
    }

    @Test("A retry keeps the content unless it starts a required module again, when the ring shows")
    func retryScreens() {
        #expect(RootScreen(phase: .running, hasBlockingFailures: false, isStartingRequiredModules: false) == .content)
        #expect(RootScreen(phase: .running, hasBlockingFailures: false, isStartingRequiredModules: true) == .progress)
        #expect(RootScreen(phase: .running, hasBlockingFailures: true, isStartingRequiredModules: true)
            == .failure(canRetry: true))
        #expect(RootScreen(phase: .stopped, hasBlockingFailures: false, isStartingRequiredModules: true) == .content)
    }

    @Test("A model whose required module failed leads the root to its failure screen")
    func fromModel() async {
        let model = AppModel(
            modules: [TestModule(id: "a", journal: Journal(), body: { _ in throw TestFailure.refused })],
            requiredModules: ["a"],
            clock: ManualClock()
        )
        await model.start()
        #expect(RootScreen(model) == .failure(canRetry: true))
    }

    @Test("SwiftUI's scene phases map to the app's activity")
    func scenePhases() {
        #expect(SceneActivity(ScenePhase.active) == .active)
        #expect(SceneActivity(ScenePhase.inactive) == .inactive)
        #expect(SceneActivity(ScenePhase.background) == .background)
    }

    @Test("The stopwatch in the environment is nil outside a root")
    func stopwatch() {
        #expect(EnvironmentValues().stopwatch == nil)
    }

    @Test("The root's words come from the kit's String Catalog")
    func strings() {
        for resource in [RootStrings.starting, RootStrings.failureTitle, RootStrings.failureMessage,
                         RootStrings.misconfiguredMessage, RootStrings.tryAgain] {
            #expect(!String(localized: resource).isEmpty)
        }
        #expect(String(localized: RootStrings.tryAgain) == "Try Again")
    }

    @Test("The root writes the screen it shows at notice and a retry at info, under app.root")
    func events() {
        let sink = InMemoryLogSink()
        let events = RootEvents(log: testLog(sink))
        events.showing(.progress)
        events.showing(.failure(canRetry: true))
        events.showing(.failure(canRetry: false))
        events.showing(.content)
        events.retried()
        #expect(sink.entries.allSatisfy { $0.category == "app.root" })
        #expect(sink.entries.map(\.level) == [.notice, .notice, .notice, .notice, .info])
        #expect(sink.entries.map(\.message) == [
            "showing the progress screen", "showing the failure screen", "showing the misconfigured screen",
            "showing the content screen", "trying start-up again"
        ])
    }

    @Test("A root can be made over a model with any content, with the app's mark for its start-up screen or without")
    func builds() {
        let model = AppModel(modules: [], clock: ManualClock())
        let root = AppRoot(model: model, theme: .glass, role: SceneRole("compose")) { Text("Shop") }
        #expect(type(of: root) == AppRoot<Text, EmptyView>.self)
        let branded = AppRoot(model: model) {
            Text("Shop")
        } brand: {
            Image(systemName: "bag.fill")
        }
        #expect(type(of: branded) == AppRoot<Text, Image>.self)
    }

    @Test("The app's mark sits in a square as wide as the progress ring under it, at each theme's sizes")
    func brandSide() {
        #expect(RootLook.ringSize == .large)
        for family in Theme.Family.allCases {
            let sizes = family.theme.sizes
            #expect(RootLook.brandSide(sizes) == sizes.ringDiameter(.large), "\(family)")
        }
    }
}
