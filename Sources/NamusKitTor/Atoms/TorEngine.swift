import Foundation

/// The Tor implementation an ``EmbeddedTorClient`` runs: the seam a compiled Tor library plugs into.
///
/// NamusKitTor itself holds no Tor code. An engine is a thin Swift type over a Tor library built separately for the
/// app's platforms, for example over Arti; no such engine ships with the kit yet. The client starts it, reads its
/// status, and stops it; the engine does nothing on its own initiative.
///
/// ## Implementing an engine
///
/// ``start(dataDirectory:socksPort:)`` and ``stop()`` are called one at a time, never overlapping, in the order the
/// client decides. ``status()`` may be called at any moment, from any task, and must be quick.
///
/// Report progress as a number alone: a bootstrap's text description can name relays and addresses, which a log
/// mustn't carry.
public protocol TorEngine: Sendable {
    /// Starts Tor, and returns once it runs, before its bootstrap finishes.
    ///
    /// The engine creates the directory when it's missing. Tor keeps its state and directory cache there between
    /// runs, which makes the next bootstrap quicker.
    ///
    /// - Parameters:
    ///   - dataDirectory: Where Tor keeps its state and cache: a directory only this engine uses.
    ///   - socksPort: The loopback port for the SOCKS5 proxy, or 0 to let the engine choose a free one.
    /// - Throws: ``TorError/startFailed(code:)`` with the library's code when Tor can't start.
    func start(dataDirectory: URL, socksPort: UInt16) async throws(TorError)

    /// What Tor is doing now.
    func status() -> TorEngineStatus

    /// Stops Tor, a bootstrap under way included, and returns once its run has ended. Does nothing when it isn't
    /// running.
    func stop() async
}

/// What a ``TorEngine`` is doing at one moment.
public struct TorEngineStatus: Sendable, Hashable {
    /// Whether Tor runs, bootstrapping or ready. False before it starts, and once its run ends.
    public var isRunning: Bool
    /// The bootstrap's progress, from 0 to 100. 100 means Tor can build circuits.
    public var bootstrapPercent: Int
    /// Where the SOCKS5 proxy accepts connections, on whatever address the engine listens on, or nil while it doesn't.
    public var proxy: SOCKSProxy?

    /// Creates a status.
    ///
    /// - Parameters:
    ///   - isRunning: Whether Tor runs.
    ///   - bootstrapPercent: The bootstrap's progress, from 0 to 100; values outside are clamped when read.
    ///   - proxy: Where the proxy accepts connections, or nil while it doesn't.
    public init(isRunning: Bool, bootstrapPercent: Int, proxy: SOCKSProxy?) {
        self.isRunning = isRunning
        self.bootstrapPercent = bootstrapPercent
        self.proxy = proxy
    }

    /// The bootstrap's progress as a fraction from 0 to 1, clamped.
    var progress: Double {
        Double(min(max(bootstrapPercent, 0), 100)) / 100
    }

    /// The proxy Tor offers now: once the bootstrap is complete and the proxy accepts connections; nil before.
    var readyProxy: SOCKSProxy? {
        guard isRunning, bootstrapPercent >= 100 else { return nil }
        return proxy
    }
}
