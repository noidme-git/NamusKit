import NamusKitCore

/// A part of an app that starts and stops with it: a kit's services wired up, a store opened, a connection made.
///
/// A module declares what it needs (``dependencies``) and what it offers (``capabilities``); the app lists its modules
/// once, and an ``AppModel`` works out the order, starts them one by one, and stops them in reverse. A module that
/// fails to start leaves the app running: it, and every module that needs it, is marked unavailable.
///
/// ```swift
/// struct CheckoutModule: Module {
///     let id: ModuleID = "checkout"
///     let navigator: Navigator
///     let checkout: Checkout
///
///     var dependencies: [ModuleDependency] { [.module("catalog"), .capability(.payments)] }
///
///     var routes: [RouteHandler] {
///         [RouteHandler("order", path: "orders/{number}", parameters: ["number": .integer(in: 1...)]) { route in
///             await navigator.showOrder(route.integer("number"))
///         }]
///     }
///
///     func start(with context: any ModuleContext) async throws {
///         let payments = try context.value(for: .payments)
///         try await checkout.start(payments: payments)
///     }
/// }
/// ```
///
/// Every requirement but ``id`` and ``start(with:)`` has a default that does nothing. A module is a value the app
/// makes once; keep its state in the services it starts, which are actors or `@Observable` models of their own.
///
/// A module's start must end: it's given a time limit (``ModuleTimeouts``), after which it's cancelled and marked
/// failed, so check for cancellation in long work. A module whose start fails isn't stopped: undo what it began before
/// throwing, or when it's cancelled. One that ignores its cancellation and starts after all is stopped once its start
/// ends, unless a retry has begun starting it again by then; a retry waits for that stop, and so does shutdown. One
/// whose start ends while the app stops is stopped then, maybe after what it needs, and the app stops after it; one
/// whose start ends after the app stopped is stopped when it ends.
public protocol Module: Sendable {
    /// The module's name, unique among the app's modules, written in code.
    var id: ModuleID { get }

    /// What the module needs started before it starts. None by default.
    var dependencies: [ModuleDependency] { get }

    /// The capabilities the module provides, each handed over with ``ModuleContext/provide(_:for:)`` while it
    /// starts. A module that starts without providing one of them is marked failed. None by default.
    var capabilities: [AnyCapability] { get }

    /// The places in the app the module's links lead to. Each opens only while the module runs, and no two routes in
    /// the app may share a name or the links they match. Read once, when the app model is made. None by default.
    var routes: [RouteHandler] { get }

    /// Adds what the module contributes for other kits to read, before anything starts, such as wipe steps or
    /// settings sections. Called once, in start-up order. Adds nothing by default.
    func register(into registry: inout Registry)

    /// Starts the module, after everything it depends on has started.
    ///
    /// Read the capabilities it depends on, and provide the ones it declares, through `context`.
    ///
    /// - Throws: Any error, which marks the module failed and every module that needs it unavailable.
    func start(with context: any ModuleContext) async throws

    /// Stops the module, before anything it depends on stops. Called only for a module that started, in time or, its
    /// cancellation ignored, after its time limit; a start that ends that late while the app stops, or after it
    /// stopped, is stopped as it ends, maybe after what it depends on. Does nothing by default.
    func stop() async

    /// Tells a started module the app's activity changed: it came to the front, stopped taking input, or went to the
    /// background. Does nothing by default.
    func sceneActivityChanged(to activity: SceneActivity) async
}

extension Module {
    /// No dependencies.
    public var dependencies: [ModuleDependency] {
        []
    }

    /// No routes.
    public var routes: [RouteHandler] {
        []
    }

    /// No capabilities.
    public var capabilities: [AnyCapability] {
        []
    }

    /// Adds nothing.
    public func register(into registry: inout Registry) {}

    /// Does nothing.
    public func stop() async {}

    /// Does nothing.
    public func sceneActivityChanged(to activity: SceneActivity) async {}
}
