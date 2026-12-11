import Foundation
import NamusKitCore
import Testing
@testable import NamusKitApp

/// The kit's small values: identifiers, capabilities, dependencies, scene activity, progress, time limits, origins,
/// routes and errors.
struct ValueTests {
    @Test("A capability erased keeps its name, its type and whether it allows many providers")
    func capabilities() {
        #expect(AnyCapability(Capability<Int>.number) == AnyCapability(Capability<Int>("number")))
        #expect(AnyCapability(Capability<Int>.number) != AnyCapability(Capability<String>.numberAsText))
        let many = Capability<Int>("number", allowsManyProviders: true)
        #expect(AnyCapability(Capability<Int>("number")) != AnyCapability(many))
        #expect(AnyCapability(Capability<Int>.numbers).allowsManyProviders)
        #expect(AnyCapability(Capability<Int>.number).description == "number")
    }

    @Test("A dependency names a module or a capability, and can be made optional")
    func dependencies() {
        let module = ModuleDependency.module("catalog")
        #expect(module.target == .module("catalog"))
        #expect(module.isOptional == false)
        #expect(module.optional.isOptional)
        #expect(module.optional.target == module.target)
        let number = AnyCapability(Capability<Int>.number)
        #expect(ModuleDependency.capability(Capability<Int>.number).target == .capability(number))
    }

    @Test("Scene activity is ordered from background to active")
    func sceneActivity() {
        #expect(SceneActivity.allCases.sorted() == [.background, .inactive, .active])
        #expect([SceneActivity.inactive, .active, .background].max() == .active)
        #expect(SceneActivity.inactive.description == "inactive")
    }

    @Test("Progress is the share settled, and complete when there's nothing to start")
    func progress() {
        #expect(StartupProgress().fractionCompleted == 1)
        #expect(StartupProgress(settledCount: 1, totalCount: 4).fractionCompleted == 0.25)
        #expect(StartupProgress(settledCount: 5, totalCount: 4).fractionCompleted == 1)
    }

    @Test("A module's start limit is its override, or the default")
    func timeouts() {
        let timeouts = ModuleTimeouts(start: .seconds(3), startOverrides: ["store": .seconds(30)])
        #expect(timeouts.startTimeout(for: "store") == .seconds(30))
        #expect(timeouts.startTimeout(for: "other") == .seconds(3))
        #expect(ModuleTimeouts().stop == .seconds(5))
        #expect(ModuleTimeouts().sceneChange == .seconds(2))
    }

    @Test("Origins are lower case, and web schemes are never custom ones")
    func origins() {
        let origins = LinkOrigins(schemes: ["Shop", "HTTPS", "http"], hosts: ["Shop.Example"])
        #expect(origins.schemes == ["shop"])
        #expect(origins.hosts == ["shop.example"])
    }

    @Test("A route reads each parameter by its type, and nil for any other")
    func routeAccessors() {
        let id = UUID()
        let route = Route(name: "order", parameters: [
            "number": .integer(7), "note": .text("hi"), "id": .uuid(id), "gift": .boolean(true)
        ])
        #expect(route.integer("number") == 7)
        #expect(route.text("note") == "hi")
        #expect(route.uuid("id") == id)
        #expect(route.boolean("gift") == true)
        #expect(route.integer("note") == nil)
        #expect(route.text("missing") == nil)
        #expect(route.scene == .main)
        #expect(route.source == .app)
    }

    @Test("Failures compare by module and reason, not by the error")
    func failures() {
        let one = ModuleFailure(module: "a", reason: .threw, error: TestFailure.refused)
        let two = ModuleFailure(module: "a", reason: .threw, error: CancellationError())
        #expect(one == two)
        #expect(one != ModuleFailure(module: "b", reason: .threw))
        #expect(ModuleFailure(module: "a", reason: .dependencyUnavailable("b")).isDependencyFailure)
        #expect(one.isDependencyFailure == false)
        #expect(ModuleStatus.started(duration: .zero).isStarted)
        #expect(ModuleStatus.stopped.isStarted == false)
    }

    @Test("An error says what to fix, naming what's involved, and logs only names written in code")
    func errors() {
        let cycle = AppError.dependencyCycle(["a", "b", "a"])
        #expect(cycle.description.contains("a → b → a"))
        #expect(cycle.logDescription == "AppError.dependencyCycle a→b→a")
        let missing = AppError.missingProvider(capability: "payments", requiredBy: "checkout")
        #expect(missing.description == "checkout depends on the capability payments, which no module provides.")
        #expect(AppError.missingModule("x", requiredBy: nil).logDescription
            == "AppError.missingModule x requiredBy=app")
        #expect(AppError.invalidParameter(route: "order", parameter: "number").logDescription
            == "AppError.invalidParameter order.number")

        let sink = InMemoryLogSink()
        testLog(sink).error("failed: \(AppError.duplicateProvider(capability: "pay", modules: ["a", "b"]))")
        #expect(sink.entries.map(\.message) == ["failed: AppError.duplicateProvider pay modules=a, b"])
    }

    @Test("Identifiers and roles read as their names")
    func names() {
        let id: ModuleID = "catalog"
        #expect(id == ModuleID("catalog"))
        #expect(id.description == "catalog")
        #expect(SceneRole.main.description == "main")
        #expect(LinkSource.notification.description == "notification")
    }
}
