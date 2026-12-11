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
///     @State private var model = AppModel(
///         modules: [CatalogModule(), PaymentsModule(), CheckoutModule()],
///         linkOrigins: LinkOrigins(schemes: ["shop"], hosts: ["shop.example"]),
///         requiredModules: ["catalog"],
///         log: log
///     )
///
///     var body: some Scene {
///         WindowGroup {
///             AppRoot(model: model, theme: .glass, log: log) { ContentView() }
///         }
///     }
/// }
/// ```
///
/// When the modules or routes don't fit together (a cycle, a missing provider, two routes for the same links), the
/// model makes no attempt to start: its ``phase`` is ``LifecyclePhase/misconfigured(_:)`` with an error naming what to
/// fix. When a module fails to start, it, and every module that needs it, is marked in ``statuses`` and listed in
/// ``failures``, and the rest of the app runs; ``start()`` again tries the ones that didn't start.
///
/// The model writes to the log under "app.lifecycle" (each phase, and each module's start and stop with how long it
/// took), "app.scenes" (activity changes and what each module was told), "app.routes" (each link opened, deferred or
/// refused, by route name and module, never its parameters or text), and through the parts it's made of, under
/// "app.graph" and "app.capabilities".
@MainActor
@Observable
public final class AppModel {
    /// Where the app is in its life.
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
    let timeLimit: TimeLimit
    /// The log as the app gave it, for the modules.
    let appLog: Log
    let log: Log
    let sceneLog: Log
    let routeLog: Log

    /// The modules running, in the order they started.
    @ObservationIgnored var started: [ModuleID] = []
    /// The latest route opened while the app was starting.
    @ObservationIgnored var pendingRoute: Route?
    /// Each open scene's activity.
    @ObservationIgnored var scenes: [UUID: SceneActivity] = [:]
    @ObservationIgnored var startTask: Task<Void, Never>?
    @ObservationIgnored var stopTask: Task<Void, Never>?
    /// The latest delivery of an activity change, which the next one waits for, so modules hear changes in order.
    @ObservationIgnored var sceneDelivery: Task<Void, Never>?
    @ObservationIgnored var isStopRequested = false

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
        timeLimit = TimeLimit(stopwatch: stopwatch)
        capabilities = CapabilityRegistry(log: log)
        self.timeouts = timeouts
        self.requiredModules = requiredModules
        let byID = Dictionary(modules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.modules = byID

        var graph: DependencyGraph?
        var table = RouteTable(origins: linkOrigins, log: log)
        var registry = Registry()
        var handlers: [String: RouteHandler] = [:]
        var owners: [String: ModuleID] = [:]
        var problem: AppError?
        do throws(AppError) {
            let resolved = try DependencyGraph(modules, log: log)
            graph = resolved
            let ids = Set(resolved.order)
            if let unknown = requiredModules.sorted(by: { $0.rawValue < $1.rawValue }).first(where: { !ids.contains($0) }) {
                throw AppError.missingModule(unknown, requiredBy: nil)
            }
            for id in resolved.order {
                byID[id]?.register(into: &registry)
                // A route a module adds is that module's; one of the same name added later replaces it in place, as
                // any entry in a registry does.
                for handler in registry.entries(of: RouteHandler.self) where owners[handler.id] == nil {
                    owners[handler.id] = id
                }
            }
            for handler in registry.entries(of: RouteHandler.self) + routes {
                try table.add(handler.pattern)
                handlers[handler.id] = handler
            }
        } catch {
            problem = error
        }
        self.graph = problem == nil ? graph : nil
        self.registry = registry
        self.routes = table
        self.handlers = handlers
        routeOwners = owners
        order = (problem == nil ? graph?.order : nil) ?? modules.map(\.id)
        statuses = Dictionary(modules.map { ($0.id, ModuleStatus.waiting) }, uniquingKeysWith: { first, _ in first })
        if let problem {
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

    // MARK: Starting

    /// Starts every module that isn't running, in start-up order, and returns when start-up has ended.
    ///
    /// Each module starts once everything it needs is running, within its time limit; one that fails, and every
    /// module that needs it, is marked failed and start-up goes on. Calling it while start-up is under way waits for
    /// that start-up; calling it again once the app runs tries the modules that didn't start. A link opened while
    /// the app was starting opens when start-up ends. Does nothing when the modules don't fit together.
    public func start() async {
        if let stopTask {
            await stopTask.value
        }
        if let startTask {
            await startTask.value
            return
        }
        if case .misconfigured(let problem) = phase {
            log.error("can't start: \(problem)")
            return
        }
        let task = Task {
            await self.runStartup()
            self.startTask = nil
        }
        startTask = task
        await task.value
    }

    private func runStartup() async {
        guard let graph else { return }
        isStopRequested = false
        let pending = order.filter { statuses[$0]?.isStarted != true }
        phase = .starting
        progress = StartupProgress(settledCount: 0, totalCount: pending.count)
        log.info("start-up began: \(pending.count) of \(order.count) modules to start")
        let began = stopwatch.elapsed
        for id in pending {
            guard !isStopRequested, !Task.isCancelled else { break }
            progress.currentModule = id
            await startModule(id, graph: graph)
            progress.settledCount += 1
        }
        progress.currentModule = nil
        let duration = stopwatch.elapsed - began
        guard !isStopRequested, !Task.isCancelled else {
            log.notice("start-up ended early after \(duration): the app is stopping")
            return
        }
        phase = .running
        let failed = failures.count
        if failed == 0 {
            log.info("start-up ended in \(duration): \(order.count) modules running")
        } else {
            log.warning("start-up ended in \(duration) with \(failed) of \(order.count) modules not running")
        }
        if !blockingFailures.isEmpty {
            log.error("\(blockingFailures.count) required modules aren't running")
        }
        await openPendingRoute()
    }

    private func startModule(_ id: ModuleID, graph: DependencyGraph) async {
        guard let module = modules[id] else { return }
        if let blocker = unavailableDependency(of: id, in: graph) {
            statuses[id] = .failed(ModuleFailure(module: id, reason: .dependencyUnavailable(blocker)))
            log.warning("\(public: id) is unavailable: \(public: blocker) isn't running")
            return
        }
        statuses[id] = .starting
        log.debug("starting \(public: id)")
        capabilities.open(for: id)
        let context = StartContext(
            module: id,
            log: appLog,
            stopwatch: stopwatch,
            registry: registry,
            sceneActivity: sceneActivity,
            dependencies: Set(module.dependencies.compactMap { dependency in
                if case .capability(let capability) = dependency.target { capability } else { nil }
            }),
            provisions: Set(module.capabilities),
            capabilities: capabilities
        )
        let limit = timeouts.startTimeout(for: id)
        let began = stopwatch.elapsed
        let outcome = await timeLimit.run(within: limit) {
            try await module.start(with: context)
        }
        let duration = stopwatch.elapsed - began
        let failure: ModuleFailure
        switch outcome {
        case .finished:
            let missing = module.capabilities.first { !capabilities.hasProvision(of: $0.name, by: id) }
            guard let missing else {
                statuses[id] = .started(duration: duration)
                started.append(id)
                log.info("started \(public: id) in \(duration)")
                return
            }
            log.error("\(public: id) started in \(duration) without providing \(public: missing.name)")
            failure = ModuleFailure(module: id, reason: .capabilityNotProvided(missing.name))
            // It did start, so it's stopped, to undo what it began.
            await runStop(of: module)
        case .threw(let error):
            log.error("\(public: id) failed to start after \(duration): \(error)")
            failure = ModuleFailure(module: id, reason: .threw, error: error)
        case .timedOut:
            log.error("\(public: id) didn't start within \(limit), and was cancelled")
            failure = ModuleFailure(module: id, reason: .timedOut(after: limit))
        case .cancelled:
            log.warning("\(public: id)'s start was cancelled after \(duration)")
            failure = ModuleFailure(module: id, reason: .cancelled)
        }
        capabilities.close(for: id)
        statuses[id] = .failed(failure)
    }

    /// The first module a required dependency of `id` waits for that isn't running, or nil when all it needs runs.
    private func unavailableDependency(of id: ModuleID, in graph: DependencyGraph) -> ModuleID? {
        for requirement in graph.requirements[id, default: []] where !requirement.dependency.isOptional {
            // No providers but the module itself: it provides what it needs.
            guard let first = requirement.providers.first else { continue }
            // One running provider is enough: a module or a capability with one provider has only one, and a
            // capability with many needs at least one.
            if !requirement.providers.contains(where: { statuses[$0]?.isStarted == true }) {
                return first
            }
        }
        return nil
    }

    // MARK: Stopping

    /// Stops every running module, in the reverse of the order they started, and returns when they have.
    ///
    /// A start-up under way is cancelled first: the module starting is cancelled and marked failed, and the modules
    /// after it stay waiting. Each module has its time limit to stop, after which it's cancelled and the app moves on.
    /// A link waiting for start-up is dropped. Calling it while the app is stopping waits for that stop.
    public func stop() async {
        if let stopTask {
            await stopTask.value
            return
        }
        if let startTask {
            isStopRequested = true
            startTask.cancel()
            await startTask.value
        }
        switch phase {
        case .misconfigured, .idle, .stopped:
            log.debug("nothing to stop")
            return
        case .starting, .running, .stopping:
            break
        }
        let task = Task {
            await self.runShutdown()
            self.stopTask = nil
        }
        stopTask = task
        await task.value
    }

    private func runShutdown() async {
        phase = .stopping
        let stopping = Array(started.reversed())
        log.info("shutdown began: \(stopping.count) modules to stop")
        let began = stopwatch.elapsed
        for id in stopping {
            guard let module = modules[id] else { continue }
            statuses[id] = .stopping
            await runStop(of: module)
            capabilities.close(for: id)
            statuses[id] = .stopped
        }
        started = []
        if pendingRoute != nil {
            pendingRoute = nil
            routeLog.notice("dropped the route waiting for start-up: the app stopped")
        }
        phase = .stopped
        log.info("shutdown ended in \(stopwatch.elapsed - began)")
    }

    /// Stops one module within its time limit, and logs how it went.
    private func runStop(of module: any Module) async {
        let id = module.id
        let began = stopwatch.elapsed
        let outcome = await timeLimit.run(within: timeouts.stop) {
            await module.stop()
        }
        let duration = stopwatch.elapsed - began
        switch outcome {
        case .finished, .threw:
            log.info("stopped \(public: id) in \(duration)")
        case .timedOut:
            log.warning("\(public: id) didn't stop within \(timeouts.stop), and was cancelled")
        case .cancelled:
            log.warning("\(public: id)'s stop was cancelled after \(duration)")
        }
    }

    /// A copy of `log` under `category`.
    private static func log(_ log: Log, _ category: String) -> Log {
        var log = log
        log.category = category
        return log
    }
}
