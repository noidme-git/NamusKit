import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// Every operation of the kit that starts, stops, decides, refuses or fails writes to the log it's given: under its
/// "app.<part>" category, at the level docs/KITS.md sets, and never with a link's text, a parameter's value or a
/// scene's identifier.
///
/// The tests put "zebra" in every link, query and parameter, and check that no entry shows it or a UUID. They drive
/// the app model, an organism, so they sit with the organisms. The root's events are covered with the templates.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let journal = Journal()
    let clock = ManualClock()
    let scene = UUID()

    var log: Log {
        testLog(sink, redactor: Redactor(salt: Data(0..<32)))
    }

    /// The categories the kit writes under; app.root is written by the template.
    static let categories: Set = [
        "app.lifecycle", "app.graph", "app.capabilities", "app.routes", "app.scenes", "app.root"
    ]

    /// The kit's types that write nothing, and why.
    static let silent: [String: String] = [
        "ModuleID, SceneRole, SceneActivity, LinkSource, LinkOrigins": "values",
        "Capability, AnyCapability, Dependency": "values a module declares",
        "ModuleStatus, ModuleFailure, LifecyclePhase, StartupProgress, ModuleTimeouts, LinkOutcome":
            "values the model reports",
        "Route, RouteValue, RoutePattern, RouteParameter, RouteHandler": "values; the table and the model log matches",
        "AppError": "an error; whoever throws or catches it logs it",
        "TimeLimit": "a race; the model logs each outcome"
    ]

    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(found, "No \(level) entry under \(category) says \"\(fragment)\"", sourceLocation: sourceLocation)
    }

    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(!entries.isEmpty, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(Self.categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            #expect(!entry.message.lowercased().contains("zebra"), "\(entry.message)", sourceLocation: sourceLocation)
            #expect(!entry.message.contains(scene.uuidString), "\(entry.message)", sourceLocation: sourceLocation)
            #expect(entry.message.firstMatch(of: /[0-9a-fA-F]{8}-[0-9a-fA-F]{4}/) == nil, "\(entry.message)",
                sourceLocation: sourceLocation)
        }
    }

    func module(
        _ id: ModuleID,
        needs: [Dependency] = [],
        provides: [AnyCapability] = [],
        routes: [RouteHandler] = [],
        body: @escaping @Sendable (any ModuleContext) async throws -> Void = { _ in },
        stopBody: @escaping @Sendable () async -> Void = {},
        sceneBody: @escaping @Sendable (SceneActivity) async -> Void = { _ in }
    ) -> TestModule {
        TestModule(id: id, dependencies: needs, capabilities: provides, routes: routes, journal: journal,
                   body: body, stopBody: stopBody, sceneBody: sceneBody)
    }

    @Test("Start-up and shutdown write each phase at info, each module's start and stop, and failures at error")
    func lifecycle() async {
        let number = AnyCapability(Capability<Int>.number)
        let model = AppModel(
            modules: [
                module("catalog", needs: [.module("ghost").optional], provides: [number]) { context in
                    try context.provide(1, for: .number)
                },
                module("broken") { _ in throw TestFailure.refused },
                module("after", needs: [.module("broken")]),
                module("lazy", provides: [AnyCapability(Capability<Int>.numbers)]),
                module("slow", stopBody: { await Gate().waitIgnoringCancellation() })
            ],
            requiredModules: ["broken"],
            timeouts: ModuleTimeouts(stop: .seconds(1)),
            clock: clock,
            log: log
        )
        await model.start()
        let shutdown = Task { await model.stop() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await shutdown.value
        await model.stop()

        expectEntry(.debug, "app.graph", "catalog has no ghost, an optional dependency")
        expectEntry(.debug, "app.graph", "ordered 5 modules")
        expectEntry(.debug, "app.lifecycle", "ready to start 5 modules with 0 routes")
        expectEntry(.info, "app.lifecycle", "start-up began: 5 of 5 modules to start")
        expectEntry(.debug, "app.lifecycle", "starting catalog")
        expectEntry(.debug, "app.capabilities", "catalog provided number")
        expectEntry(.info, "app.lifecycle", "started catalog in 0.0 seconds")
        expectEntry(.error, "app.lifecycle", "broken failed to start after 0.0 seconds: TestFailure.refused")
        expectEntry(.warning, "app.lifecycle", "after is unavailable: broken isn't running")
        expectEntry(.error, "app.lifecycle", "lazy started in 0.0 seconds without providing numbers")
        expectEntry(.warning, "app.lifecycle", "start-up ended in 0.0 seconds with 3 of 5 modules not running")
        expectEntry(.error, "app.lifecycle", "1 required modules aren't running")
        expectEntry(.info, "app.lifecycle", "shutdown began: 2 modules to stop")
        expectEntry(.warning, "app.lifecycle", "slow didn't stop within 1.0 seconds, and was cancelled")
        expectEntry(.info, "app.lifecycle", "stopped catalog in")
        expectEntry(.debug, "app.capabilities", "withdrew 1 capabilities of catalog")
        expectEntry(.info, "app.lifecycle", "shutdown ended in 1.0 seconds")
        expectEntry(.debug, "app.lifecycle", "nothing to stop")
        expectNothingPersonal()
    }

    @Test("A start that times out or is cancelled writes why, and a start-up cut short says so")
    func timeoutsAndCancellation() async throws {
        let began = Gate()
        let model = AppModel(
            modules: [
                module("slow") { _ in try await Gate().wait() },
                module("second") { _ in
                    began.open()
                    try await Gate().wait()
                }
            ],
            timeouts: ModuleTimeouts(start: .seconds(5), startOverrides: ["second": .seconds(60)]),
            clock: clock,
            log: log
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        try await began.wait()
        await model.stop()
        await startup.value
        expectEntry(.error, "app.lifecycle", "slow didn't start within 5.0 seconds, and was cancelled")
        expectEntry(.warning, "app.lifecycle", "second's start was cancelled after")
        expectEntry(.notice, "app.lifecycle", "start-up ended early after")
        expectNothingPersonal()
    }

    @Test("A misconfigured app writes what doesn't fit at error, and again when it's asked to start")
    func misconfigured() async {
        let model = AppModel(modules: [module("a", needs: [.module("ghost")])], clock: clock, log: log)
        await model.start()
        expectEntry(.error, "app.graph", "couldn't order 1 modules: AppError.missingModule ghost requiredBy=a")
        expectEntry(
            .error,
            "app.lifecycle",
            "the app's modules don't fit together: AppError.missingModule ghost requiredBy=a"
        )
        expectEntry(.error, "app.lifecycle", "can't start: AppError.missingModule ghost requiredBy=a")
        expectNothingPersonal()
    }

    @Test("Scene changes write each scene at debug, the app's activity at info, and slow modules at warning")
    func scenes() async {
        let model = AppModel(
            modules: [module("slow", sceneBody: { _ in await Gate().waitIgnoringCancellation() }), module("quick")],
            timeouts: ModuleTimeouts(sceneChange: .seconds(2)),
            clock: clock,
            log: log
        )
        await model.start()
        let change = Task { await model.setActivity(.active, ofScene: scene, role: SceneRole("compose")) }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        await change.value
        await model.removeScene(scene)
        expectEntry(.debug, "app.scenes", "a compose scene is active")
        expectEntry(.info, "app.scenes", "the app is active")
        expectEntry(.warning, "app.scenes", "slow took longer than 2.0 seconds over active")
        expectEntry(.debug, "app.scenes", "told quick the app is active")
        expectEntry(.debug, "app.scenes", "a scene closed, 0 open")
        expectEntry(.info, "app.scenes", "the app is background")
        expectNothingPersonal()
    }

    @Test("Links write the route and module opened, deferred or refused, and the reason, never the link")
    func links() async throws {
        let search = RouteHandler("search", path: "search", parameters: ["q": .text()]) { _ in }
        let product = RouteHandler("product", path: "products/{id}", parameters: ["id": .token()]) { _ in }
        let model = AppModel(
            modules: [
                module("catalog", routes: [product]),
                module("broken", routes: [search]) { _ in throw TestFailure.refused }
            ],
            routes: [RouteHandler("home", path: "") { _ in }],
            linkOrigins: LinkOrigins(schemes: ["shop"]),
            clock: clock,
            log: log
        )
        _ = await model.open(try #require(URL(string: "shop://products/zebra")))
        _ = await model.open(path: "products/zebra-two", query: ["zebra": "zebra"], from: .notification)
        await model.start()
        _ = await model.open(try #require(URL(string: "shop://search?q=zebra")))
        _ = await model.open(try #require(URL(string: "shop://zebra/zebra?zebra=zebra")))
        _ = await model.open(Route(name: "zebra"))
        _ = await model.open(Route(name: "home"))
        expectEntry(.debug, "app.routes", "added the route product")
        expectEntry(.debug, "app.routes", "matched the route product from url")
        expectEntry(.info, "app.routes", "the route product of catalog waits for start-up")
        expectEntry(.notice, "app.routes", "the route product replaced the one waiting for start-up")
        expectEntry(.debug, "app.routes", "opening the route product, which waited for start-up")
        expectEntry(.info, "app.routes", "opened the route product of catalog from notification")
        expectEntry(.warning, "app.routes", "refused the route search: broken isn't running")
        expectEntry(.warning, "app.routes", "refused a link from url: AppError.unknownRoute")
        expectEntry(.warning, "app.routes", "refused a route from app: no route has its name")
        expectEntry(.info, "app.routes", "opened the route home of app from app")
        expectNothingPersonal()
    }

    @Test("A link waiting when the app stops is dropped at notice; links after it are refused at warning")
    func linksAndStopping() async throws {
        let began = Gate()
        let model = AppModel(
            modules: [module("slow", routes: [RouteHandler("home", path: "") { _ in }]) { _ in
                began.open()
                try await Gate().wait()
            }],
            clock: clock,
            log: log
        )
        let startup = Task { await model.start() }
        try await began.wait()
        _ = await model.open(Route(name: "home"))
        await model.stop()
        await startup.value
        _ = await model.open(Route(name: "home"))
        expectEntry(.notice, "app.routes", "dropped the route waiting for start-up: the app stopped")
        expectEntry(.warning, "app.routes", "refused the route home of slow: the app isn't running")
        expectNothingPersonal()
    }

    @Test("Reading or providing capabilities a module didn't declare writes a warning")
    func capabilities() async {
        let model = AppModel(
            modules: [module("a") { context in
                _ = try? context.value(for: Capability<Int>.number)
                try? context.provide(1, for: .number)
            }],
            clock: clock,
            log: log
        )
        await model.start()
        expectEntry(.warning, "app.capabilities", "a read number without declaring it")
        expectEntry(.warning, "app.capabilities", "a provided number without declaring it")
        expectNothingPersonal()
    }

    @Test("The kit's silent types are listed, with why they write nothing")
    func silentTypes() {
        #expect(Self.silent.count == 6)
        #expect(Self.silent.values.allSatisfy { !$0.isEmpty })
    }
}
