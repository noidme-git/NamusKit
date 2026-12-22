import NamusKitCore

extension AppModel {
    // MARK: Starting

    /// Starts every module that isn't running, in start-up order, and returns when start-up has ended.
    ///
    /// Each module starts once everything it needs is running, within its time limit; one that fails, and every
    /// module that needs it, is marked failed and start-up goes on. Calling it while start-up is under way waits for
    /// that start-up. A link opened while the app was starting opens when start-up ends. Does nothing when the
    /// modules don't fit together.
    ///
    /// Calling it again once the app runs is a retry: the modules that didn't start go back to
    /// ``ModuleStatus/waiting`` and are tried again, while ``phase`` stays ``LifecyclePhase/running`` and the modules
    /// already running carry on, as do links to them. ``progress`` reports the retry.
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
            let hasEnded = await self.runStartup()
            self.startTask = nil
            if hasEnded {
                await self.openPendingRoute()
            }
        }
        startTask = task
        await task.value
    }

    /// Starts the modules that aren't running; returns whether start-up ran to its end, rather than being cut short by
    /// a stop.
    private func runStartup() async -> Bool {
        guard let graph else { return false }
        isStopRequested = false
        let pending = order.filter { statuses[$0]?.isStarted != true }
        // A retry leaves the app running: only the modules it tries are waiting again.
        let isRetry = phase == .running
        for id in pending {
            statuses[id] = .waiting
        }
        if !isRetry {
            phase = .starting
        }
        progress = StartupProgress(settledCount: 0, totalCount: pending.count)
        if isRetry {
            log.info("retry began: \(pending.count) of \(order.count) modules to start")
        } else {
            log.info("start-up began: \(pending.count) of \(order.count) modules to start")
        }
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
            return false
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
        return true
    }

    private func startModule(_ id: ModuleID, graph: DependencyGraph) async {
        guard let module = modules[id] else { return }
        if let blocker = unavailableDependency(of: id, in: graph) {
            statuses[id] = .failed(ModuleFailure(module: id, reason: .dependencyUnavailable(blocker)))
            log.warning("\(public: id) is unavailable: \(public: blocker) isn't running")
            return
        }
        if let lateStop = lateStops.removeValue(forKey: id) {
            log.debug("waiting for \(public: id) to stop after its late start before starting it again")
            await lateStop.value
        }
        statuses[id] = .starting
        log.debug("starting \(public: id)")
        capabilities.open(for: id)
        let context = startContext(for: module)
        let limit = timeouts.startTimeout(for: id)
        let began = stopwatch.elapsed
        let failure: ModuleFailure
        do throws(StartFailure) {
            try await runStart(of: module, with: context, within: limit)
            let duration = stopwatch.elapsed - began
            let missing = module.capabilities.first { !capabilities.hasProvision(of: $0.name, by: id) }
            guard let missing else {
                statuses[id] = .started(duration: duration)
                started.append(id)
                toldActivity[id] = context.sceneActivity
                log.info("started \(public: id) in \(duration)")
                await catchUpOnActivity(of: id)
                return
            }
            log.error("\(public: id) started in \(duration) without providing \(public: missing.name)")
            failure = ModuleFailure(module: id, reason: .capabilityNotProvided(missing.name))
            // It did start, so it's stopped, to undo what it began.
            await runStop(of: module)
        } catch {
            let duration = stopwatch.elapsed - began
            switch error {
            case .threw(let error):
                log.error("\(public: id) failed to start after \(duration): \(error)")
                failure = ModuleFailure(module: id, reason: .threw, error: error)
            case .ended(.timedOut):
                log.error("\(public: id) didn't start within \(limit), and was cancelled")
                failure = ModuleFailure(module: id, reason: .timedOut(after: limit))
            case .ended(.cancelled):
                log.warning("\(public: id)'s start was cancelled after \(duration)")
                failure = ModuleFailure(module: id, reason: .cancelled)
            }
        }
        capabilities.close(for: id)
        statuses[id] = .failed(failure)
    }

    /// Runs `module`'s start within `limit`, cancelling it once the limit passes or start-up is cancelled, and taking
    /// in its end if it comes after that.
    private func runStart(
        of module: any Module,
        with context: StartContext,
        within limit: Duration
    ) async throws(StartFailure) {
        let id = module.id
        try await Deadline.run(
            within: limit,
            on: stopwatch,
            orThrow: { .ended($0) },
            onLateEnd: { [weak self] result, ending in
                guard let model = self else { return }
                Task { @MainActor in model.startEndedLate(id, result: result, after: ending) }
            },
            { () async throws(StartFailure) in
                do {
                    try await module.start(with: context)
                } catch {
                    throw .threw(error)
                }
            }
        )
    }

    /// Takes in a start that ended after the model stopped waiting for it, at the module's time limit or as start-up
    /// was cancelled. A module that started then is stopped, as the app doesn't count it running, unless a retry has
    /// begun starting it again meanwhile; one whose start failed then has undone what it began, as a start must.
    private func startEndedLate(_ id: ModuleID, result: Result<Void, StartFailure>, after ending: Deadline.Ending) {
        guard case .success = result else {
            log.debug("\(public: id)'s start ended late, failing: nothing to stop")
            return
        }
        switch statuses[id] {
        case .starting?, .started?:
            log.warning("\(public: id) started late, while a retry starts it again: it's left to the retry")
            return
        default:
            break
        }
        guard let module = modules[id] else { return }
        switch ending {
        case .timedOut:
            log.warning("\(public: id) started after its time limit, and is stopped")
        case .cancelled:
            log.warning("\(public: id) started after its start was cancelled, and is stopped")
        }
        let previous = lateStops[id]
        lateStops[id] = Task {
            await previous?.value
            await self.runStop(of: module)
        }
    }

    /// Tells a module that has just started of an activity change it missed while it started, after the changes
    /// already on their way, and before the next module starts.
    private func catchUpOnActivity(of id: ModuleID) async {
        guard toldActivity[id] != sceneActivity else { return }
        sceneLog.debug("\(public: id) started while the app became \(public: sceneActivity)")
        await deliverActivityChange(sceneActivity).value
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
    /// after it stay waiting. An activity change on its way to the modules ends next, within its time limit, and none
    /// is delivered after it. Each module has its time limit to stop, after which it's cancelled and the app moves on.
    /// A link waiting for start-up is dropped. Calling it while the app is stopping, from anywhere, waits for that
    /// stop: each module stops once.
    public func stop() async {
        if let stopTask {
            await stopTask.value
            return
        }
        if let startTask {
            isStopRequested = true
            startTask.cancel()
            await startTask.value
            // Another call may have begun the shutdown while this one waited for start-up to end.
            if let stopTask {
                await stopTask.value
                return
            }
        }
        switch phase {
        case .misconfigured, .idle, .stopping, .stopped:
            log.debug("nothing to stop")
            return
        case .starting, .running:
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
        // No change is delivered from here on: the one on its way ends, within its time limit, before a module stops.
        await sceneDelivery?.value
        // A late stop under way now ends before anything its module needs stops.
        await waitForLateStops()
        let stopping = Array(started.reversed())
        log.info("shutdown began: \(stopping.count) modules to stop")
        let began = stopwatch.elapsed
        for id in stopping {
            guard let module = modules[id] else { continue }
            statuses[id] = .stopping
            await runStop(of: module)
            capabilities.close(for: id)
            toldActivity[id] = nil
            statuses[id] = .stopped
        }
        started = []
        // A start that ended late while the modules stopped has its stop under way only now: the app stops after it.
        await waitForLateStops()
        if pendingRoute != nil {
            pendingRoute = nil
            routeLog.notice("dropped the route waiting for start-up: the app stopped")
        }
        phase = .stopped
        log.info("shutdown ended in \(stopwatch.elapsed - began)")
    }

    /// Waits for each stop under way after a late start, those that begin while it waits too, until none is left.
    private func waitForLateStops() async {
        while let lateStop = lateStops.popFirst() {
            log.debug("waiting for \(public: lateStop.key) to stop after its late start before the app stops")
            await lateStop.value.value
        }
    }

    /// Stops one module within its time limit, and logs how it went.
    private func runStop(of module: any Module) async {
        let id = module.id
        let began = stopwatch.elapsed
        do throws(Deadline.Ending) {
            try await Deadline.run(
                within: timeouts.stop,
                on: stopwatch,
                orThrow: { $0 },
                { () async throws(Deadline.Ending) in await module.stop() }
            )
            log.info("stopped \(public: id) in \(stopwatch.elapsed - began)")
        } catch {
            switch error {
            case .timedOut:
                log.warning("\(public: id) didn't stop within \(timeouts.stop), and was cancelled")
            case .cancelled:
                log.warning("\(public: id)'s stop was cancelled after \(stopwatch.elapsed - began)")
            }
        }
    }
}

/// Why a module's start, held to its time limit, didn't end in time without failing.
private enum StartFailure: Error {
    /// The start threw this error in time.
    case threw(any Error)
    /// The model stopped waiting: the limit passed, or start-up was cancelled.
    case ended(Deadline.Ending)
}
