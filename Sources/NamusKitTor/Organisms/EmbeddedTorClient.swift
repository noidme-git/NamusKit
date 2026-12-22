import Foundation
import NamusKitCore

/// A Tor client that runs a ``TorEngine`` inside the app: it starts and stops the engine, follows its bootstrap on an
/// injected clock, and reports its state.
///
/// ```swift
/// let client = EmbeddedTorClient(
///     engine: engine,
///     dataDirectory: applicationSupport.appending(path: "tor"),
///     log: log
/// )
/// await client.start()
/// let proxy = try await client.proxy()
/// ```
///
/// It reads the engine's status every ``BootstrapPolicy/checkInterval``. Once the bootstrap reaches 100% and the
/// proxy accepts connections, the client is ``TorState/ready(_:)``, and from then on checks the engine only every
/// ``BootstrapPolicy/readyCheckInterval``, to notice an engine that stopped or a proxy that moved. A bootstrap that
/// takes longer than the policy's timeout is reported as ``TorError/bootstrapTimedOut``, never left to look like a
/// slow one; under the default policy it goes on, and the client becomes ready if it finishes later. A ``start()``
/// while a bootstrap is under way never starts it over, which would throw away what it has downloaded.
///
/// When the engine's run ends on its own, the client starts it again after a growing delay, up to the policy's
/// ``BootstrapPolicy/maximumRestarts`` in a row, then reports ``TorError/engineExited``.
///
/// Calls to the engine never overlap: a ``stop()`` made while a start is reaching the engine waits for it, then stops
/// the engine, and a start after a stop waits until the engine has stopped. Stop the client before releasing it, and
/// wait for the stop: a client released while it isn't off still stops its engine, but in a task of its own that
/// nobody can wait for.
///
/// It logs under "tor": what it's asked to do, the bootstrap's progress, readiness, timeouts, restarts and failures.
/// Never the proxy's address or port, the data directory, or anything about circuits.
public actor EmbeddedTorClient: TorClient {
    private let engine: any TorEngine
    private let dataDirectory: URL
    private let socksPort: UInt16
    private let policy: BootstrapPolicy
    private let stopwatch: Stopwatch
    private let broadcast = StateBroadcast<TorState>(.off)
    private let log: Log

    /// Bumped by every start from off or failed and every stop: work for an older run ends when it sees a newer one.
    private var run = 0
    /// The task following the current run's engine, while it does.
    private var watcher: Task<Void, Never>?
    /// The engine's last call, a start or a stop: the next one waits for it, so they never overlap.
    private var lastOperation: Task<Void, Never>?
    /// How many calls to the engine are queued or under way.
    private var operationsInFlight = 0
    /// When the current bootstrap began, as a stopwatch reading.
    private var startedAt = Duration.zero
    /// When the current bootstrap must be ready by, as a stopwatch reading.
    private var deadline = Duration.zero
    /// Whether the current bootstrap has passed its deadline, and been reported.
    private var isOverdue = false
    /// The engine's restarts in a row since it was last ready.
    private var restarts = 0
    /// The bootstrap's progress when it was last logged, from 0 to 100.
    private var loggedPercent: Int?

    /// Creates a client that's off until it's started.
    ///
    /// - Parameters:
    ///   - engine: The Tor implementation the client runs.
    ///   - dataDirectory: Where the engine keeps its state and cache between runs: a directory only it uses, such as
    ///     one in Application Support. Keeping it makes the next bootstrap much quicker.
    ///   - socksPort: The loopback port for the engine's SOCKS5 proxy, or 0, the default, to let the engine choose a
    ///     free one. The state always carries the proxy the engine really listens on.
    ///   - policy: How long a bootstrap may take, what happens when it takes longer, and how often the engine is
    ///     restarted.
    ///   - clock: The clock the bootstrap is followed and timed on. Tests pass one they move by hand.
    ///   - log: Where the client logs, under "tor".
    public init(
        engine: some TorEngine,
        dataDirectory: URL,
        socksPort: UInt16 = 0,
        policy: BootstrapPolicy = BootstrapPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.engine = engine
        self.dataDirectory = dataDirectory
        self.socksPort = socksPort
        self.policy = policy
        stopwatch = Stopwatch(clock)
        var log = log
        log.category = "tor"
        self.log = log
    }

    deinit {
        let lastOperation = lastOperation
        watcher?.cancel()
        let state = broadcast.state
        guard state != .off else { return }
        log.notice("Released while \(public: state.name); stopping the engine")
        Task { [engine] in
            await lastOperation?.value
            await engine.stop()
        }
    }

    /// Where the client is now.
    public nonisolated var state: TorState {
        broadcast.state
    }

    /// A stream of the client's state: the state when it's made, then each change, in order.
    public nonisolated func stateUpdates() -> AsyncStream<TorState> {
        broadcast.makeStream()
    }

    /// Returns once at least `count` streams of the client's state are open: a test's hook to know a reader, such as
    /// ``TorClient/proxy()``, is waiting before it moves the client.
    nonisolated func waitForWatchers(count: Int) async {
        await broadcast.waitForWatchers(count: count)
    }

    /// Starts the engine and follows its bootstrap, if the client is off or failed. Returns once the engine has
    /// started, or failed to.
    ///
    /// While the client is starting or ready, it does nothing. After a ``TorError/bootstrapTimedOut`` whose bootstrap
    /// goes on, it gives the bootstrap another ``BootstrapPolicy/timeout`` without starting it over.
    public func start() async {
        switch state {
        case .starting, .ready:
            log.debug("Already \(public: state.name); the start changes nothing")
            return
        case .failed(.bootstrapTimedOut) where watcher != nil:
            beginBootstrapWindow()
            log.info("Starting again: the bootstrap under way goes on, for another \(policy.timeout)")
            set(.starting(progress: engine.status().progress))
            return
        case .off, .failed:
            break
        }
        run += 1
        let run = run
        restarts = 0
        beginBootstrapWindow()
        log.info("Starting")
        set(.starting(progress: 0))
        await serially { await self.launch(run) }
    }

    /// Stops the engine, a bootstrap under way included, and moves the client to ``TorState/off`` at once. Returns
    /// once the engine has stopped, also when an earlier stop is still stopping it.
    public func stop() async {
        guard state != .off else {
            guard operationsInFlight > 0 else {
                log.debug("Already off; the stop changes nothing")
                return
            }
            log.debug("Already off; waiting for the engine's last call")
            await lastOperation?.value
            return
        }
        log.info("Stopping, from \(public: state.name)")
        run += 1
        watcher?.cancel()
        watcher = nil
        set(.off)
        await serially { await self.engine.stop() }
        log.debug("The engine stopped")
    }

    // MARK: The engine's calls

    /// Runs `operation` after the engine's last call has finished, and returns what it returns.
    private func serially<Value: Sendable>(_ operation: @escaping @Sendable () async -> Value) async -> Value {
        let previous = lastOperation
        let task = Task {
            await previous?.value
            return await operation()
        }
        lastOperation = Task { _ = await task.value }
        operationsInFlight += 1
        let value = await task.value
        operationsInFlight -= 1
        return value
    }

    /// Starts the engine for `run`, unless a stop has overtaken it, and follows it once it has started.
    private func launch(_ run: Int) async {
        guard run == self.run else {
            log.debug("A stop overtook the start before it reached the engine")
            return
        }
        do {
            try await engine.start(dataDirectory: dataDirectory, socksPort: socksPort)
        } catch {
            guard run == self.run else { return }
            log.error("The engine didn't start: \(error)")
            set(.failed(error))
            return
        }
        guard run == self.run else {
            log.debug("A stop came while the engine started; it stops next")
            return
        }
        log.debug("The engine started; following its bootstrap")
        let stopwatch = stopwatch
        watcher = Task { [weak self] in
            while let interval = await self?.check(run) {
                do {
                    try await stopwatch.sleep(for: interval)
                } catch {
                    return
                }
            }
        }
    }

    // MARK: Following the engine

    /// Reads the engine's status for `run` and acts on it. Returns how long to wait before the next check, or nil to
    /// stop following the engine.
    private func check(_ run: Int) async -> Duration? {
        guard run == self.run, !Task.isCancelled else { return nil }
        let status = engine.status()
        guard status.isRunning else {
            return await restart(run) ? policy.checkInterval : nil
        }
        if let proxy = status.readyProxy {
            becomeReady(on: proxy)
            return policy.readyCheckInterval
        }
        follow(status)
        return await checkDeadline(run, percent: status.bootstrapPercent) ? policy.checkInterval : nil
    }

    /// Moves the client to ready on `proxy`, or onto it from an older proxy.
    private func becomeReady(on proxy: SOCKSProxy) {
        switch state {
        case .ready(proxy):
            return
        case .ready:
            log.notice("The proxy moved")
        default:
            let took = stopwatch.elapsed - startedAt
            if isOverdue {
                log.notice("Ready in \(took), after its timeout")
            } else {
                log.info("Ready in \(took)")
            }
        }
        restarts = 0
        isOverdue = false
        loggedPercent = nil
        set(.ready(proxy))
    }

    /// Follows a bootstrap under way.
    private func follow(_ status: TorEngineStatus) {
        if state.isReady {
            log.warning("The proxy stopped accepting connections; waiting for it again")
            beginBootstrapWindow()
        }
        if loggedPercent != status.bootstrapPercent {
            loggedPercent = status.bootstrapPercent
            log.debug("Bootstrap at \(status.bootstrapPercent)%")
        }
        if !isOverdue {
            set(.starting(progress: status.progress))
        }
    }

    /// Reports a bootstrap past its deadline once, and acts as the policy says. Returns whether to keep following.
    private func checkDeadline(_ run: Int, percent: Int) async -> Bool {
        guard !isOverdue, stopwatch.elapsed >= deadline else { return true }
        isOverdue = true
        switch policy.afterTimeout {
        case .keepTrying:
            log.warning("Not ready within \(policy.timeout), at \(percent)%: reported; the bootstrap goes on")
            set(.failed(.bootstrapTimedOut))
            return true
        case .stop:
            log.error("Not ready within \(policy.timeout), at \(percent)%: stopping the engine")
            self.run += 1
            watcher = nil
            set(.failed(.bootstrapTimedOut))
            await serially { await self.engine.stop() }
            return false
        }
    }

    /// Starts the engine again for `run` after its run ended on its own, if the policy allows another restart.
    /// Returns whether to keep following it.
    private func restart(_ run: Int) async -> Bool {
        let wasReady = state.isReady
        guard restarts < policy.maximumRestarts else {
            log.error("The engine's run ended on its own after \(restarts) restart(s) in a row; giving up")
            watcher = nil
            set(.failed(.engineExited))
            return false
        }
        restarts += 1
        let delay = policy.delay(beforeRestart: restarts)
        log.warning("""
            The engine's run ended on its own, \(public: wasReady ? "after" : "before") it was ready; \
            restart \(restarts) of \(policy.maximumRestarts) in \(delay)
            """)
        if wasReady {
            beginBootstrapWindow()
        }
        if !isOverdue {
            set(.starting(progress: 0))
        }
        do {
            try await stopwatch.sleep(for: delay)
        } catch {
            return false
        }
        return await serially { await self.relaunch(run) }
    }

    /// Starts the engine again for `run`, unless a stop has overtaken it. Returns whether to keep following it.
    private func relaunch(_ run: Int) async -> Bool {
        guard run == self.run else { return false }
        do {
            try await engine.start(dataDirectory: dataDirectory, socksPort: socksPort)
            log.debug("The engine started again")
        } catch {
            log.warning("The engine didn't start again: \(error)")
        }
        return run == self.run
    }

    // MARK: State

    /// Gives a bootstrap starting now the policy's whole timeout.
    private func beginBootstrapWindow() {
        startedAt = stopwatch.elapsed
        deadline = startedAt + policy.timeout
        isOverdue = false
        loggedPercent = nil
    }

    /// Sets the state, logging a move to another kind of state.
    private func set(_ state: TorState) {
        if let previous = broadcast.publish(state), previous.name != state.name {
            log.debug("Now \(public: state.name)")
        }
    }
}
