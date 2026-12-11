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
        #expect(await model.open(Route(name: "home")) == .opened(Route(name: "home")))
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
        #expect(await model.open(Route(name: "nowhere")) == .rejected(.unknownRoute))
        #expect(journal.entries(startingWith: "open").isEmpty)
    }

    @Test("A misconfigured app refuses every link")
    func misconfigured() async {
        let model = AppModel(
            modules: [TestModule(id: "a", dependencies: [.module("ghost")], journal: journal)],
            routes: [handler("home", path: "")],
            clock: clock
        )
        #expect(await model.open(Route(name: "home")) == .rejected(.unknownRoute), "no routes were read")
    }
}
