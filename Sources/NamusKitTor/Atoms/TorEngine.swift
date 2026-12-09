import Foundation

/// The Tor implementation an ``EmbeddedTorClient`` runs: the seam a compiled Tor library plugs into.
///
/// NamusKitTor itself holds no Tor code. An engine is a thin Swift type over a Tor library built for the app's
/// platforms, such as Arti, shipped as a separate, optional product. The client starts it, reads its status, and stops
/// it; the engine does nothing on its own initiative.
///
/// ## The C entry points
///
/// A library that implements these five functions can be wrapped as an engine in a few lines, one call per
/// requirement. All of them return at once, except `tor_engine_stop`, and may be called from any thread:
///
/// ```c
/// // Starts Tor with its state and cache under `data_directory`, its SOCKS5 proxy on 127.0.0.1:`socks_port`
/// // (0: a free port of the library's choice). Returns 0, or a negative code when it can't start.
/// int32_t tor_engine_start(const char *data_directory, uint16_t socks_port);
/// // 1 while Tor runs, bootstrapping or ready; 0 once its run has ended, on its own or stopped.
/// int32_t tor_engine_is_running(void);
/// // The bootstrap's progress, from 0 to 100. 100 means Tor can build circuits.
/// int32_t tor_engine_bootstrap_percent(void);
/// // The port the SOCKS5 proxy accepts connections on, or 0 while it doesn't.
/// int32_t tor_engine_socks_port(void);
/// // Stops Tor, a bootstrap under way included, and returns once its run has ended. Returns 0.
/// int32_t tor_engine_stop(void);
/// ```
///
/// The library keeps no text status: a bootstrap's description can name relays and addresses, which a log mustn't
/// carry, so progress is a number alone.
///
/// ## Implementing an engine
///
/// ``start(dataDirectory:socksPort:)`` and ``stop()`` are called one at a time, never overlapping, in the order the
/// client decides. ``status()`` may be called at any moment, from any task, and must be quick.
public protocol TorEngine: Sendable {
    /// Starts Tor.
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
    /// The loopback port the SOCKS5 proxy accepts connections on, or nil while it doesn't.
    public var socksPort: UInt16?

    /// Creates a status.
    ///
    /// - Parameters:
    ///   - isRunning: Whether Tor runs.
    ///   - bootstrapPercent: The bootstrap's progress, from 0 to 100; values outside are clamped when read.
    ///   - socksPort: The port the proxy accepts connections on, or nil while it doesn't.
    public init(isRunning: Bool, bootstrapPercent: Int, socksPort: UInt16?) {
        self.isRunning = isRunning
        self.bootstrapPercent = bootstrapPercent
        self.socksPort = socksPort
    }

    /// The bootstrap's progress as a fraction from 0 to 1, clamped.
    var progress: Double {
        Double(min(max(bootstrapPercent, 0), 100)) / 100
    }

    /// The route Tor offers now: once the bootstrap is complete and the proxy accepts connections; nil before.
    var route: TorRoute? {
        guard isRunning, bootstrapPercent >= 100, let socksPort, socksPort != 0 else { return nil }
        return TorRoute(proxy: .loopback(port: socksPort))
    }
}
