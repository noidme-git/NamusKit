import Foundation
import NamusKitCore
import Observation

/// The app's one contract with its kits: it takes the app's modules and routes, starts the modules in the order their
/// dependencies give, keeps the app running when one fails, tells them when the app's activity changes, opens links
/// and notifications through the registered routes, and stops the modules in reverse.
///
/// Make one model when the app launches, and hand it to an ``AppRoot`` in each scene, which starts it and shows its
/// progress and failures:
///
/// ```swift
/// @main
/// struct ShopApp: App {
///     @State private var model: AppModel
///
///     init() {
///         let navigator = Navigator()
///         _model = State(initialValue: AppModel(
///             modules: [CatalogModule(navigator: navigator), PaymentsModule(), CheckoutModule(navigator: navigator)],
///             linkOrigins: LinkOrigins(schemes: ["shop"], hosts: ["shop.example"]),
///             requiredModules: ["catalog"],
///             log: Log(category: "shop", sink: SystemLogSink(subsystem: "com.example.shop"))
///         ))
///     }
///
///     var body: some Scene {
///         WindowGroup {
///             AppRoot(model: model, theme: .glass) { ContentView() }
///         }
///     }
/// }
/// ```
///
/// When the modules or routes don't fit together (a cycle, a missing provider, two routes for the same links), the
/// model makes no attempt to start: its ``phase`` is ``LifecyclePhase/misconfigured(_:)`` with an error naming what to
/// fix. When a module fails to start, it, and every module that needs it, is marked in ``statuses`` and listed in
/// ``failures``, and the rest of the app runs; ``start()`` again tries the ones that didn't start, while the rest
/// keeps running.
///
/// The model writes to the log under "app.lifecycle" (each phase, and each module's start and stop with how long it
/// took), "app.scenes" (activity changes and what each module was told), "app.routes" (each link opened, deferred or
/// refused, by route name and module, never its parameters or text), and through the parts it's made of, under
/// "app.graph" and "app.capabilities".
@MainActor
@Observable
public final class AppModel {
    /// Where the app is in its life. It stays ``LifecyclePhase/running`` while ``start()`` retries modules.
    public internal(set) var phase: LifecyclePhase
    /// Each module's status, by identifier.
    public internal(set) var statuses: [ModuleID: ModuleStatus]
    /// How far the latest start-up has got.
    public internal(set) var progress = StartupProgress()
    /// The app's activity, from the most active of its open scenes; in the background until a scene says otherwise.
    public internal(set) var sceneActivity = SceneActivity.background

    /// The modules, in the order they start; in the app's order when they don't fit together.
    public let order: [ModuleID]
    /// Everything the modules registered, collected in start-up order before anything starts.
    public let registry: Registry
    /// The modules the app can't be used without: while one of them isn't running, ``blockingFailures`` says why.
    public let requiredModules: Set<ModuleID>
    /// The app's clock, as a stopwatch that started when the model was made.
    public let stopwatch: Stopwatch

    let modules: [ModuleID: any Module]
    let graph: DependencyGraph?
    let routes: RouteTable
    let handlers: [String: RouteHandler]
    /// The module that registered each route; a route the app gave has none.
    let routeOwners: [String: ModuleID]
    let capabilities: CapabilityRegistry
    let timeouts: ModuleTimeouts
    /// The log as the app gave it, for the modules.
    let appLog: Log
    let log: Log
    let sceneLog: Log
    let routeLog: Log

    /// The modules running, in the order they started.
    @ObservationIgnored var started: [ModuleID] = []
    /// The activity each running module last heard, or started with.
    @ObservationIgnored var toldActivity: [ModuleID: SceneActivity] = [:]
    /// The latest route opened while the app was starting.
    @ObservationIgnored var pendingRoute: Route?
    /// Each open scene's activity.
    @ObservationIgnored var scenes: [UUID: SceneActivity] = [:]
    @ObservationIgnored var startTask: Task<Void, Never>?
    @ObservationIgnored var stopTask: Task<Void, Never>?
    /// The latest delivery of an activity change, which the next one waits for, so modules hear changes in order.
    @ObservationIgnored var sceneDelivery: Task<Void, Never>?
    @ObservationIgnored var isStopRequested = false
    /// The stops under way of modules whose start ended, without failing, after the model stopped waiting for it: a new
    /// start of the module waits for its own, and shutdown for all of them, those that begin while it runs too.
    @ObservationIgnored var lateStops: [ModuleID: Task<Void, Never>] = [:]

    /// Creates the model: works out the start-up order, collects the modules' registrations, and reads the routes.
    /// Nothing starts until ``start()``.
    ///
    /// - Parameters:
    ///   - modules: The app's modules, each once, in the order to prefer where their dependencies leave a choice.
    ///   - routes: Routes of the app's own, besides those its modules register; they open whichever modules run.
    ///   - linkOrigins: The schemes and hosts links are accepted from.
    ///   - requiredModules: The modules the app can't be used without.
    ///   - timeouts: How long a module may take to start, stop and take in an activity change.
    ///   - clock: The clock time limits and durations are measured on. Tests pass one they move by hand.
    ///   - log: Where the model and its modules write.
    public init(
        modules: [any Module],
        routes: [RouteHandler] = [],
        linkOrigins: LinkOrigins = LinkOrigins(),
        requiredModules: Set<ModuleID> = [],
        timeouts: ModuleTimeouts = ModuleTimeouts(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        appLog = log
        self.log = Self.log(log, "app.lifecycle")
        sceneLog = Self.log(log, "app.scenes")
        routeLog = Self.log(log, "app.routes")
        stopwatch = Stopwatch(clock)
        capabilities = CapabilityRegistry(log: log)
        self.timeouts = timeouts
        self.requiredModules = requiredModules
        self.modules = Dictionary(modules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let assembly = Assembly(
            modules: modules,
            routes: routes,
            origins: linkOrigins,
            required: requiredModules,
            log: log
        )
        graph = assembly.graph
        registry = assembly.registry
        self.routes = assembly.table
        handlers = assembly.handlers
        routeOwners = assembly.owners
        order = assembly.graph?.order ?? modules.map(\.id)
        statuses = Dictionary(modules.map { ($0.id, ModuleStatus.waiting) }, uniquingKeysWith: { first, _ in first })
        if let problem = assembly.problem {
            phase = .misconfigured(problem)
            self.log.error("the app's modules don't fit together: \(problem)")
        } else {
            phase = .idle
            self.log.debug("ready to start \(order.count) modules with \(handlers.count) routes")
        }
    }

    /// The modules that didn't start, or can't, in start-up order.
    public var failures: [ModuleFailure] {
        order.compactMap { id in
            if case .failed(let failure)? = statuses[id] { failure } else { nil }
        }
    }

    /// The failures of required modules: while there's one, the app can't be used.
    public var blockingFailures: [ModuleFailure] {
        failures.filter { requiredModules.contains($0.module) }
    }

    /// Whether a required module is waiting or starting, as during start-up or a retry of it.
    var isStartingRequiredModules: Bool {
        requiredModules.contains { id in
            switch statuses[id] {
            case .waiting?, .starting?: true
            default: false
            }
        }
    }

    /// A copy of `log` under `category`.
    private static func log(_ log: Log, _ category: String) -> Log {
        var log = log
        log.category = category
        return log
    }
}
