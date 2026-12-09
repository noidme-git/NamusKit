/// How an ``EmbeddedTorClient`` watches a bootstrap: how long it may take, what happens when it takes longer, how
/// often progress is read, and how often an engine whose run ends on its own is started again.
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
    /// How often the client reads the engine's progress, and checks a ready engine still runs.
    public var checkInterval: Duration
    /// How many times in a row the client starts the engine again after its run ends on its own, before it reports
    /// ``TorError/engineExited``. The count starts again each time the client becomes ready.
    public var restartLimit: Int
    /// How long the client waits before the first restart. Each restart in a row waits twice as long as the one before.
    public var restartDelay: Duration

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - timeout: The longest a bootstrap may take before it's reported; 75 seconds by default.
    ///   - afterTimeout: What happens then; ``TimeoutAction/keepTrying`` by default.
    ///   - checkInterval: How often progress is read; every second by default.
    ///   - restartLimit: How many restarts in a row after the engine's run ends on its own; 3 by default. 0 never
    ///     restarts it.
    ///   - restartDelay: The wait before the first restart, doubled for each one after; 2 seconds by default.
    public init(
        timeout: Duration = .seconds(75),
        afterTimeout: TimeoutAction = .keepTrying,
        checkInterval: Duration = .seconds(1),
        restartLimit: Int = 3,
        restartDelay: Duration = .seconds(2)
    ) {
        self.timeout = timeout
        self.afterTimeout = afterTimeout
        self.checkInterval = checkInterval
        self.restartLimit = max(restartLimit, 0)
        self.restartDelay = restartDelay
    }

    /// The wait before restart number `attempt`, counted from 1: ``restartDelay``, doubled for each restart before it.
    func delay(beforeRestart attempt: Int) -> Duration {
        restartDelay * (1 << min(max(attempt - 1, 0), 16))
    }
}
