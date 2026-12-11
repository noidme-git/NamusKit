# Building an app from kits

Put a small shop app together from three kits: a catalogue, payments and a checkout, each a module that says what it
needs and what it offers.

## Overview

The shop has three parts. The catalogue opens a store of products. Payments connects to a payment provider. The
checkout needs both: it reads products from the catalogue and charges through payments, and it opens when someone taps
a link to an order. The app shouldn't know which starts first, and a payments outage shouldn't stop people browsing.

### Name the shared pieces

Module identifiers and capabilities are constants, declared once where every module can see them:

```swift
extension ModuleID {
    static let catalog: ModuleID = "catalog"
    static let payments: ModuleID = "payments"
    static let checkout: ModuleID = "checkout"
}

extension Capability where Value == any PaymentService {
    static let payments = Capability("payments")
}

extension Capability where Value == SearchSuggestion {
    /// Every module may add suggestions to the search field.
    static let suggestions = Capability("suggestions", allowsManyProviders: true)
}
```

### Write a module for each kit

A module wraps a kit's services. It declares its dependencies and capabilities, registers its routes, and starts and
stops its services:

```swift
struct CatalogModule: Module {
    let id = ModuleID.catalog
    let store: CatalogStore

    var capabilities: [AnyCapability] { [AnyCapability(.suggestions)] }

    func register(into registry: inout Registry) {
        registry.add(RouteHandler("product", path: "products/{id}", parameters: ["id": .integer(in: 1...)]) { route in
            await Navigator.shared.showProduct(route.integer("id"))
        })
    }

    func start(with context: any ModuleContext) async throws {
        try await store.open()
        try context.provide(.popularProducts, for: .suggestions)
    }

    func stop() async {
        await store.close()
    }
}

struct PaymentsModule: Module {
    let id = ModuleID.payments
    let service: any PaymentService

    var capabilities: [AnyCapability] { [AnyCapability(.payments)] }

    func start(with context: any ModuleContext) async throws {
        try await service.connect()
        try context.provide(service, for: .payments)
    }

    func sceneActivityChanged(to activity: SceneActivity) async {
        if activity == .background { await service.pause() }
    }
}

struct CheckoutModule: Module {
    let id = ModuleID.checkout
    let checkout: Checkout

    var dependencies: [Dependency] { [.module(.catalog), .capability(.payments)] }

    func register(into registry: inout Registry) {
        registry.add(RouteHandler("order", path: "orders/{number}", parameters: [
            "number": .integer(in: 1...),
            "receipt": .boolean.optional,
        ]) { route in
            await Navigator.shared.showOrder(route.integer("number"), receipt: route.boolean("receipt") ?? false)
        })
    }

    func start(with context: any ModuleContext) async throws {
        try await checkout.start(payments: context.value(for: .payments))
    }
}
```

`Navigator.shared` stands for the app's own navigation state; in an app, hand it to the module in its initialiser.

### State the app's contract once

The app lists its modules, the links it accepts, and the modules it can't be used without:

```swift
@main
struct ShopApp: App {
    private let log = Log(category: "shop", sink: SystemLogSink(subsystem: "com.example.shop"))
    @State private var model: AppModel

    init() {
        _model = State(initialValue: AppModel(
            modules: [CheckoutModule(checkout: Checkout()), PaymentsModule(service: CardPayments()),
                      CatalogModule(store: CatalogStore())],
            linkOrigins: LinkOrigins(schemes: ["shop"], hosts: ["shop.example"]),
            requiredModules: [.catalog],
            timeouts: ModuleTimeouts(startOverrides: [.catalog: .seconds(30)]),
            log: log
        ))
    }

    var body: some Scene {
        WindowGroup {
            AppRoot(model: model, theme: .glass, log: log) {
                ShopTabs()
            }
        }
    }
}
```

The order the modules are listed in doesn't matter: the model starts the catalogue and payments before the checkout.
Had the checkout depended on a capability no module provides, or had two modules depended on each other, the model
wouldn't start at all: its phase would be `.misconfigured`, with an ``AppError`` such as "checkout depends on the
capability payments, which no module provides.", and the root would show its failure screen.

### What happens at launch

The root starts the model. It starts each module within its time limit, measured on the model's clock, and shows a
progress ring meanwhile. If payments fails to connect, payments is marked failed and the checkout, which needs it,
unavailable; the catalogue runs, and since it's the only required module, people can browse. The failures are in
``AppModel/failures`` for a screen to explain, and calling ``AppModel/start()`` again, such as when the network comes
back, tries the two again.

A link that arrives while the app starts, such as `shop://orders/1042?receipt=true` from a cold launch, waits and
opens when start-up ends. A link to the checkout while it's unavailable is refused with
``AppError/routeUnavailable(_:)``; a link with a parameter its route refuses, such as `shop://orders/-1`, never
reaches a handler.

### Notifications and other ways in

A notification carries a path rather than a URL; open it the same way, and it goes through the same checks:

```swift
await model.open(path: "orders/1042", query: ["receipt": "true"], from: .notification)
```

The app can open its own routes too, as a link would, by passing a ``Route`` to `open(_:)`.

### Testing the wiring

The model takes a clock, so tests can pass one they move by hand and check time limits without waiting, and its log,
so they can check what it wrote:

```swift
let clock = ManualClock()
let model = AppModel(modules: [SlowModule()], timeouts: ModuleTimeouts(start: .seconds(5)), clock: clock)
let startup = Task { await model.start() }
await clock.waitForSleepers(count: 1)
clock.advance(by: .seconds(5))
await startup.value
#expect(model.failures.map(\.reason) == [.timedOut(after: .seconds(5))])
```
