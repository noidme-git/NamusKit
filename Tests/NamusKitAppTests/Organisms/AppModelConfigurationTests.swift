import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// Modules or routes that don't fit together leave the model misconfigured: nothing registers, starts or stops.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppModelConfigurationTests: ModuleTesting {
    let journal = Journal()
    let clock = ManualClock()

    // MARK: Misconfigured

    @Test("Modules that don't fit together leave the model misconfigured, and nothing registers or starts")
    func misconfigured() async {
        let model = model([module("a", needs: [.module("b")]), module("b", needs: [.module("a")])])
        #expect(model.phase == .misconfigured(.dependencyCycle(["a", "b", "a"])))
        #expect(model.order == ["a", "b"])
        await model.start()
        await model.stop()
        #expect(journal.entries.isEmpty)
        #expect(model.phase == .misconfigured(.dependencyCycle(["a", "b", "a"])))
    }

    @Test("A required module the app doesn't have is a misconfiguration")
    func unknownRequired() {
        let model = model([module("a")], requiredModules: ["ghost"])
        #expect(model.phase == .misconfigured(.missingModule("ghost", requiredBy: nil)))
    }

    @Test("Routes that clash, or can't be used, are a misconfiguration")
    func badRoutes() {
        let home = RouteHandler("home", path: "") { _ in }
        let clash = AppModel(
            modules: [TestModule(id: "a", routes: [home], journal: journal)],
            routes: [RouteHandler("home", path: "other") { _ in }],
            clock: clock
        )
        #expect(clash.phase == .misconfigured(.duplicateRoute("home")))
        let broken = AppModel(modules: [], routes: [RouteHandler("broken", path: "a/{id}") { _ in }], clock: clock)
        #expect(broken.phase == .misconfigured(.invalidRoute("broken")))
    }
}
