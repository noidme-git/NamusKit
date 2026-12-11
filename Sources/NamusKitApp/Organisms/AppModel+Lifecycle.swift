import NamusKitCore

extension AppModel {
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
        let context = startContext(for: module)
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

    /// What `module` is given while it starts.
    private func startContext(for module: any Module) -> StartContext {
        StartContext(
            module: module.id,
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
}
