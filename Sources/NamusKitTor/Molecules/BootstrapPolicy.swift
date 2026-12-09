/// How an ``EmbeddedTorClient`` watches its engine: how long a bootstrap may take, what happens when it takes longer,
/// how often the engine's status is read, and how often an engine whose run ends on its own is started again.
///
/// A first bootstrap downloads the Tor network's directory, which takes a minute or more on a slow mobile network.
/// The defaults leave it that time, and keep it going past the timeout, because starting over would throw away what
/// it has downloaded.
public struct BootstrapPolicy: Sendable, Hashable {
    /// What a client does when a bootstrap isn't finished within ``timeout``.
    public enum TimeoutAction: Sendable, Hashable {
        /// Reports ``TorError/bootstrapTimedOut`` and lets the bootstrap go on: the client becomes ready if it
        /// finishes later. Starting the client again gives it another ``timeout`` without starting over.
        case keepTrying
        /// Reports ``TorError/bootstrapTimedOut`` and stops the engine.
        case stop
    }

    /// The longest a client may take to become ready after it's started, before it reports
    /// ``TorError/bootstrapTimedOut``.
    public var timeout: Duration
    /// What happens when a bootstrap takes longer than ``timeout``.
    public var afterTimeout: TimeoutAction
    /// How often the client reads the engine's progress while it isn't ready.
    public var checkInterval: Duration
    /// How often the client checks that a ready engine still runs and its proxy hasn't moved. Longer than
    /// ``checkInterval``, so a ready client wakes the device rarely.
    public var readyCheckInterval: Duration
    /// How many times in a row the client starts the engine again after its run ends on its own, before it reports
    /// ``TorError/engineExited``. The count starts again each time the client becomes ready or is started.
    public var maximumRestarts: Int
    /// How long the client waits before the first restart in a row. Each one after waits twice as long as the one
    /// before, up to ``maximumRestartDelay``.
    public var initialRestartDelay: Duration
    /// The longest the wait before a restart grows to.
    public var maximumRestartDelay: Duration

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - timeout: The longest a bootstrap may take before it's reported; 75 seconds by default.
    ///   - afterTimeout: What happens then; ``TimeoutAction/keepTrying`` by default.
    ///   - checkInterval: How often progress is read until the client is ready; every second by default.
    ///   - readyCheckInterval: How often a ready engine is checked; every 10 seconds by default.
    ///   - maximumRestarts: How many restarts in a row after the engine's run ends on its own; 3 by default. 0 never
    ///     restarts it; a negative number counts as 0.
    ///   - initialRestartDelay: The wait before the first restart, doubled for each one after; 2 seconds by default.
    ///   - maximumRestartDelay: The longest wait before a restart; 60 seconds by default.
    public init(
        timeout: Duration = .seconds(75),
        afterTimeout: TimeoutAction = .keepTrying,
        checkInterval: Duration = .seconds(1),
        readyCheckInterval: Duration = .seconds(10),
        maximumRestarts: Int = 3,
        initialRestartDelay: Duration = .seconds(2),
        maximumRestartDelay: Duration = .seconds(60)
    ) {
        self.timeout = timeout
        self.afterTimeout = afterTimeout
        self.checkInterval = checkInterval
        self.readyCheckInterval = readyCheckInterval
        self.maximumRestarts = max(maximumRestarts, 0)
        self.initialRestartDelay = initialRestartDelay
        self.maximumRestartDelay = maximumRestartDelay
    }

    /// The wait before restart number `attempt` in a row, counted from 1: ``initialRestartDelay`` doubled for each
    /// restart before it, and never more than ``maximumRestartDelay``.
    func delay(beforeRestart attempt: Int) -> Duration {
        let ceiling = max(maximumRestartDelay, .zero)
        var delay = max(initialRestartDelay, .zero)
        var doublings = max(attempt - 1, 0)
        while doublings > 0, delay < ceiling {
            delay *= 2
            doublings -= 1
        }
        return min(delay, ceiling)
    }
}
