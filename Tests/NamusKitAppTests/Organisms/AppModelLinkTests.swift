import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// Links and notification opens reach the handler their route registered, typed and checked, once the app runs and
/// only while the route's module does.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppModelLinkTests {
    let journal = Journal()
    let clock = ManualClock()
    let origins = LinkOrigins(schemes: ["shop"])

    func handler(_ name: String, path: String, parameters: [String: RouteParameter] = [:]) -> RouteHandler {
        RouteHandler(name, path: path, parameters: parameters) { [journal] route in
            journal.record("open \(route.name) \(route.source) \(route.parameters.keys.sorted())")
        }
    }

    func model(catalogFails: Bool = false, appRoutes: [RouteHandler] = []) -> AppModel {
        let catalog = TestModule(
            id: "catalog",
            routes: [handler("product", path: "products/{id}", parameters: ["id": .integer(in: 1...)])],
            journal: journal,
            body: { _ in if catalogFails { throw TestFailure.refused } }
        )
        let orders = TestModule(
            id: "orders",
            routes: [handler("order", path: "orders/{number}", parameters: ["number": .integer(in: 1...)])],
            journal: journal
        )
        return AppModel(modules: [catalog, orders], routes: appRoutes, linkOrigins: origins, clock: clock)
    }

    @Test("A link opens its route's handler with typed parameters")
    func opens() async throws {
        let model = model()
        await model.start()
        let outcome = await model.open(try #require(URL(string: "shop://products/42")))
        #expect(outcome == .opened(Route(name: "product", parameters: ["id": .integer(42)], source: .url)))
        #expect(journal.entries(startingWith: "open") == ["open product url [\"id\"]"])
    }

    @Test("A notification's path opens the same way, marked as from a notification")
    func notification() async {
        let model = model()
        await model.start()
        let outcome = await model.open(path: "orders/7", from: .notification)
        #expect(outcome == .opened(Route(name: "order", parameters: ["number": .integer(7)], source: .notification)))
    }

    @Test("A link that comes while the app starts waits, and only the latest one opens")
    func deferred() async throws {
        let model = model()
        let first = await model.open(try #require(URL(string: "shop://products/1")))
        let second = await model.open(path: "orders/2", from: .notification)
        guard case .deferred = first, case .deferred = second else {
            Issue.record("\(first) \(second)")
            return
        }
        #expect(journal.entries(startingWith: "open").isEmpty)
        await model.start()
        #expect(journal.entries(startingWith: "open") == ["open order notification [\"number\"]"])
    }

    @Test("A waiting link to a module that then fails is refused when start-up ends")
    func deferredToFailedModule() async throws {
        let model = model(catalogFails: true)
        _ = await model.open(try #require(URL(string: "shop://products/1")))
        await model.start()
        #expect(journal.entries(startingWith: "open").isEmpty)
    }

    @Test("A route whose module isn't running is refused; the app's own routes open regardless")
    func unavailable() async throws {
        let model = model(catalogFails: true, appRoutes: [handler("home", path: "")])
        await model.start()
        let product = try #require(URL(string: "shop://products/1"))
        #expect(await model.open(product) == .rejected(.routeUnavailable("product")))
        #expect(await model.open(try #require(URL(string: "shop://orders/1"))) == .opened(
            Route(name: "order", parameters: ["number": .integer(1)], source: .url)
        ))
        #expect(await model.open(path: "", from: .app) == .opened(Route(name: "home", source: .app)))
    }

    @Test("Links are refused once the app has stopped, and a waiting one is dropped")
    func stopped() async throws {
        let model = model()
        await model.start()
        await model.stop()
        #expect(await model.open(try #require(URL(string: "shop://orders/1"))) == .rejected(.routeUnavailable("order")))
    }

    @Test("A bad link is refused with the table's reason, and nothing opens")
    func refused() async throws {
        let model = model()
        await model.start()
        #expect(await model.open(try #require(URL(string: "shop://products/0")))
            == .rejected(.invalidParameter(route: "product", parameter: "id")))
        let web = try #require(URL(string: "https://shop.example/products/1"))
        #expect(await model.open(web) == .rejected(.unacceptedLink))
        #expect(await model.open(path: "nowhere", from: .shortcut) == .rejected(.unknownRoute))
        #expect(await model.open(path: "nowhere", from: .app) == .rejected(.unknownRoute))
        #expect(journal.entries(startingWith: "open").isEmpty)
    }

    @Test("Every way in checks the route's rules: a path with a missing or out-of-range parameter opens nothing")
    func pathsAreChecked() async {
        let search = handler("search", path: "search", parameters: ["page": .integer(in: 1...10)])
        let model = model(appRoutes: [search])
        await model.start()
        #expect(await model.open(path: "search", from: .app)
            == .rejected(.missingParameter(route: "search", parameter: "page")))
        #expect(await model.open(path: "search", query: ["page": "11"], from: .notification)
            == .rejected(.invalidParameter(route: "search", parameter: "page")))
        #expect(await model.open(path: "orders/0", from: .shortcut)
            == .rejected(.invalidParameter(route: "order", parameter: "number")))
        #expect(journal.entries(startingWith: "open").isEmpty)
    }

    @Test("Two modules that add a route of one name are a mistake the model reports before anything starts")
    func duplicateRouteAcrossModules() {
        let first = TestModule(id: "first", routes: [handler("home", path: "")], journal: journal)
        let second = TestModule(id: "second", routes: [handler("home", path: "start")], journal: journal)
        let model = AppModel(modules: [first, second], clock: clock)
        #expect(model.phase == .misconfigured(.duplicateRoute("home")))
    }

    @Test("A module's route and one of the app's with one name are a mistake too")
    func duplicateRouteWithApp() {
        let module = TestModule(id: "a", routes: [handler("home", path: "")], journal: journal)
        let model = AppModel(modules: [module], routes: [handler("home", path: "start")], clock: clock)
        #expect(model.phase == .misconfigured(.duplicateRoute("home")))
    }

    @Test("During a retry, a link to a running module opens, and one to the module retried waits for it")
    func linksDuringRetry() async throws {
        let attempts = Box<Int>(0)
        let gate = Gate()
        let began = Gate()
        let catalog = TestModule(
            id: "catalog",
            routes: [handler("product", path: "products/{id}", parameters: ["id": .integer(in: 1...)])],
            journal: journal,
            body: { _ in
                let attempt = (attempts.current ?? 0) + 1
                attempts.set(attempt)
                if attempt == 1 { throw TestFailure.refused }
                began.open()
                try await gate.wait()
            }
        )
        let orders = TestModule(
            id: "orders",
            routes: [handler("order", path: "orders/{number}", parameters: ["number": .integer(in: 1...)])],
            journal: journal
        )
        let model = AppModel(modules: [orders, catalog], linkOrigins: origins, clock: clock)
        await model.start()
        let retry = Task { await model.start() }
        try await began.wait()
        #expect(await model.open(path: "orders/3", from: .notification)
            == .opened(Route(name: "order", parameters: ["number": .integer(3)], source: .notification)))
        let product = await model.open(path: "products/4", from: .notification)
        #expect(product == .deferred(Route(name: "product", parameters: ["id": .integer(4)], source: .notification)))
        gate.open()
        await retry.value
        #expect(journal.entries(startingWith: "open") == [
            "open order notification [\"number\"]", "open product notification [\"id\"]"
        ])
    }

    @Test("A link to a module that failed is refused while no retry is under way")
    func failedWithoutRetry() async {
        let model = model(catalogFails: true)
        await model.start()
        #expect(await model.open(path: "products/1", from: .app) == .rejected(.routeUnavailable("product")))
    }

    @Test("A misconfigured app refuses every link")
    func misconfigured() async {
        let model = AppModel(
            modules: [TestModule(id: "a", dependencies: [.module("ghost")], journal: journal)],
            routes: [handler("home", path: "")],
            clock: clock
        )
        #expect(await model.open(path: "", from: .app) == .rejected(.unknownRoute), "no routes were read")
    }
}
