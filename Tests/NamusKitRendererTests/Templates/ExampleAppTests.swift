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
    /// answers through `backends`, under `limits`.
    ///
    /// - Returns: The run the host makes once it appears.
    func startShop(backends: ScriptedBackends, limits: RendererLimits = .standard) async throws -> TestRun {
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
            limits: limits,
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

    /// The shop's product screen, opened as a person's tap on the first product on its home screen opens it, and its
    /// Add to Cart button, drawn enabled.
    func openFirstProduct(in run: TestRun) async throws -> (product: ScreenSession, add: ResolvedNode) {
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
        let addButton = run.context(product).resolve(bar, at: JSONPointer(tokens: ["bottomBar"]), locals: LocalScope())
        guard case .component(let add, let modifiers) = addButton else {
            throw BuiltInFailure.notDrawn
        }
        #expect(modifiers.isDisabled == false)
        return (product, add)
    }

    /// A person taps the first product on the shop's home screen, then taps Add to Cart: the request reaches the
    /// backend, and the cart holds what the backend answered.
    @Test func theShopsAddToCartSendsItsRequestAndChangesTheCart() async throws {
        let backends = ScriptedBackends(answers: Self.answers)
        let run = try await startShop(backends: backends)
        let (product, add) = try await openFirstProduct(in: run)
        #expect(await run.run("tap", on: add, in: product))

        let request = try #require(backends.requests.first { $0.endpoint == "shop.addToCart" })
        #expect(request.method == .post && request.path.description == "cart/lines")
        #expect(request.body.map { String(decoding: $0, as: UTF8.self) } == #"{"productID":"p-1","quantity":1}"#)
        #expect(run.runtime.appState.value(of: "cartCount") == .integer(3))
        #expect(product.store.value(of: "showsAdded") == .bool(true))
        #expect(product.store.value(of: "isAdding") == .bool(false))
        #expect(product.alert == nil)
    }

    // MARK: The baseline's run bounds, held to the runner

    /// What the shop's backend answers Add to Cart with.
    static let answers: [QualifiedName: Data] = ["shop.addToCart": Data(#"{"lineCount":3}"#.utf8)]

    /// A bound on a run that the baseline measures by walking the example's action lists, as `RunWalk` does.
    enum RunBound: CaseIterable, Sendable {
        case actionsPerRun, runDepth

        /// What the walk counts of this bound for `run`.
        func count(of run: RunWalk.Run) -> Int {
            switch self {
            case .actionsPerRun: run.actions
            case .runDepth: run.depth
            }
        }

        /// The standard limits, with this bound at `value`.
        func limits(at value: Int) -> RendererLimits {
            var limits = RendererLimits.standard
            switch self {
            case .actionsPerRun: limits.actionsPerRun = value
            case .runDepth: limits.runDepth = value
            }
            return limits
        }

        /// The one warning Add to Cart's run writes when this bound, at `value`, is one short of what it takes.
        func warning(at value: Int) -> String {
            switch self {
            case .actionsPerRun: "Ended a run at actionsPerRun: it took the \(value) actions one run may take"
            case .runDepth: "Refused to run addToCart: too deep, or not on this screen"
            }
        }
    }

    /// The shop's longest run, Add to Cart's, takes as many actions from the runner, and nests as many named lists, as
    /// the baseline's walk counts: with either bound at the walk's count the runner runs it to its end with no
    /// warning, and one below it, the runner stops it with one. So the counts the baseline records for actionsPerRun
    /// and runDepth are the runner's own, not only the walk's.
    @Test(arguments: RunBound.allCases)
    func theShopsLongestRunTakesWhatTheBaselineCounts(_ bound: RunBound) async throws {
        let shop = try await startShop(backends: ScriptedBackends(answers: Self.answers))
        let (screen, button) = try await openFirstProduct(in: shop)
        let walked = RunWalk.run(try #require(button.node.events["tap"]), on: try #require(screen.definition))
        // Add to Cart is the shop's longest run and its deepest: the run the baseline's counts come from.
        #expect(walked == RunWalk(app: shop.runtime.app).worst)
        let count = bound.count(of: walked)

        let atTheCount = try await addToCart(under: bound.limits(at: count))
        #expect(atTheCount.runnerWarnings == [])
        #expect(atTheCount.runtime.appState.value(of: "cartCount") == .integer(3))
        let below = try await addToCart(under: bound.limits(at: count - 1))
        #expect(below.runnerWarnings == [bound.warning(at: count - 1)])
    }

    /// The shop started under `limits`, once a person opened its first product and tapped Add to Cart, and the run
    /// the tap started has ended.
    func addToCart(under limits: RendererLimits) async throws -> TestRun {
        let run = try await startShop(backends: ScriptedBackends(answers: Self.answers), limits: limits)
        let (product, add) = try await openFirstProduct(in: run)
        #expect(await run.run("tap", on: add, in: product))
        return run
    }
}

private extension TestRun {
    /// The messages of the warnings the run's action runner wrote, in order.
    var runnerWarnings: [String] {
        entries("renderer.actions").filter { $0.level == .warning }.map(\.message)
    }
}
