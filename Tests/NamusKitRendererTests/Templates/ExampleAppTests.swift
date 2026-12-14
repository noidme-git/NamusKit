import Foundation
import NamusKitApp
import NamusKitCore
import NamusKitLanguage
import NamusKitRendererTesting
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

/// The example apps run end to end through the renderer's public entry, as an app starts them: NamusKitApp's
/// `AppModel` starts an ``AppHostModule``, which loads the project from the app's bundle, checked against its own lock
/// as a release build, and the host runs it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ExampleAppTests {
    /// The shop's own kit, as an app's would be: it registers the enumeration the shop's products and its availability
    /// component use.
    struct CatalogModule: Module {
        let id: ModuleID = "catalog"

        func register(into registry: inout Registry) {
            registry.add(ExampleRegistrations.availability)
        }

        func start(with context: any ModuleContext) async throws {}
    }

    /// The shop example, from a bundle holding its files as they are, started as an app starts it with a backend that
    /// answers through `backends`.
    ///
    /// - Returns: The run the host makes once it appears.
    func startShop(backends: ScriptedBackends) async throws -> TestRun {
        let shop = try ExampleProjects.contents("shop")
        let written = try TestBundle(shop)
        defer { written.remove() }
        let clock = ManualClock(startDate: TestRun.startDate)
        let sink = InMemoryLogSink()
        let signal = LogSignal()
        let links = LinkRecorder()
        var configuration = RendererConfiguration(
            adapters: try TestRegistrations.adapters(),
            capabilities: CapabilityPolicy(allowing: ["api.send"]),
            strings: try ExampleProjects.strings(shop),
            data: InMemoryDataSources([
                "shop.products": .loaded(ShopContent.rows),
                "shop.product": .loaded(ShopContent.product())
            ]),
            inAppLinks: links,
            backends: backends,
            clock: clock,
            startDate: TestRun.startDate,
            log: TestRun.log(sink, signal: signal)
        )
        configuration.randomUnit = { 0 }
        let renderer = AppHostModule(
            bundle: written.bundle,
            build: .release,
            configuration: configuration,
            clock: clock
        )
        let model = AppModel(modules: [CatalogModule(), renderer], clock: clock)
        await model.start()
        #expect(model.failures.isEmpty)
        let loaded: ValidatedApp? = if case .ready(let app, _) = renderer.app.phase { app } else { nil }
        let errors = sink.entries.filter { $0.level == .error }.map(\.message)
        let app = try #require(loaded, "The shop didn't start: \(errors)")
        // As the host does when it first appears.
        let runtime = renderer.app.runtime(for: app)
        runtime.start()
        return TestRun(
            hosted: renderer.app,
            runtime: runtime,
            sink: sink,
            signal: signal,
            recorder: CapabilityRecorder(),
            links: links,
            clock: clock
        )
    }

    /// A person taps the first product on the shop's home screen, then taps Add to Cart: the request reaches the
    /// backend, and the cart holds what the backend answered.
    @Test func theShopsAddToCartSendsItsRequestAndChangesTheCart() async throws {
        let backends = ScriptedBackends(answers: ["shop.addToCart": Data(#"{"lineCount":3}"#.utf8)])
        let run = try await startShop(backends: backends)

        let home = try await run.top()
        let products = try #require(try run.resolve(["slots", "loaded", "children", "0"], in: home)).0
        let first = try #require(run.context(home).forEachContent(of: products).rows.first)
        let content = try #require(products.node.slots["content"])
        let rowPath = products.path.appending("slots").appending("content")
        guard case .component(let row, _) = run.context(home).resolve(content, at: rowPath, locals: first.locals) else {
            throw BuiltInFailure.notDrawn
        }
        #expect(await run.run("tap", on: row, in: home))

        let product = try await run.top()
        #expect(product.instance.screen == "product")
        let bar = try #require(product.definition?.bottomBar)
        let barPath = JSONPointer(tokens: ["bottomBar"])
        let addButton = run.context(product).resolve(bar, at: barPath, locals: LocalScope())
        guard case .component(let add, let modifiers) = addButton else {
            throw BuiltInFailure.notDrawn
        }
        #expect(modifiers.isDisabled == false)
        #expect(await run.run("tap", on: add, in: product))

        let request = try #require(backends.requests.first { $0.endpoint == "shop.addToCart" })
        #expect(request.method == .post && request.path.description == "cart/lines")
        #expect(request.body.map { String(decoding: $0, as: UTF8.self) } == #"{"productID":"p-1","quantity":1}"#)
        #expect(run.runtime.appState.value(of: "cartCount") == .integer(3))
        #expect(product.store.value(of: "showsAdded") == .bool(true))
        #expect(product.store.value(of: "isAdding") == .bool(false))
        #expect(product.alert == nil)
    }
}
