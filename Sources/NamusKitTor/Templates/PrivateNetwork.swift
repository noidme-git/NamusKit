import Foundation
import NamusKitCore
import Synchronization

/// A Tor client and the sessions on it, wired to a "hide my address" setting: Tor runs only while the policy needs
/// it, and traffic takes the path the policy picks.
///
/// ```swift
/// let network = PrivateNetwork(
///     client: EmbeddedTorClient(engine: engine, dataDirectory: directory, log: log),
///     isAddressHidden: settings.hidesAddress,
///     log: log
/// )
/// await network.start()
/// // When the person changes the setting:
/// await network.setAddressHidden(true)
/// // For each request or socket:
/// let routed = try await network.session()
/// ```
///
/// Show ``client``'s ``TorClient/stateUpdates()`` to tell the person how Tor is doing.
///
/// It logs under "tor.network": the setting's changes, and Tor started or stopped for them.
public actor PrivateNetwork {
    /// The Tor client: watch its state to show how Tor is doing.
    public nonisolated let client: any TorClient
    /// The sessions traffic goes on.
    public nonisolated let sessions: TorSessions
    private let policy: RoutingPolicy
    private let setting: Setting
    private let log: Log

    /// Creates the wiring. Tor doesn't start until ``start()``.
    ///
    /// - Parameters:
    ///   - client: The Tor client to run while the policy needs it.
    ///   - policy: When traffic goes through Tor, and what happens when Tor can't carry it.
    ///   - isAddressHidden: Whether the person has asked to hide their network address, at first.
    ///   - isolationKey: Keeps the Tor session's traffic on circuits of its own (see ``TorSessions``); nil by default.
    ///   - configure: Adjusts each session's configuration before it's made (see ``TorSessions``).
    ///   - log: Where it logs, under "tor.network"; the client takes its own, and the sessions write under
    ///     "tor.sessions".
    public init(
        client: some TorClient,
        policy: RoutingPolicy = RoutingPolicy(),
        isAddressHidden: Bool,
        isolationKey: String? = nil,
        configure: @escaping @Sendable (URLSessionConfiguration) -> Void = { _ in },
        log: Log = .disabled
    ) {
        let setting = Setting(isAddressHidden)
        self.client = client
        self.policy = policy
        self.setting = setting
        sessions = TorSessions(
            client: client,
            policy: policy,
            isAddressHidden: { setting.isAddressHidden },
            isolationKey: isolationKey,
            configure: configure,
            log: log
        )
        var log = log
        log.category = "tor.network"
        self.log = log
    }

    /// Whether the person has asked to hide their network address.
    public nonisolated var isAddressHidden: Bool {
        setting.isAddressHidden
    }

    /// Starts Tor if the policy needs it now, or stops it if it doesn't: call it once the app is running.
    public func start() async {
        await apply()
    }

    /// Records whether the person has asked to hide their network address, and starts or stops Tor to match.
    ///
    /// - Parameter isHidden: Whether the address is hidden now.
    public func setAddressHidden(_ isHidden: Bool) async {
        guard setting.exchange(isHidden) != isHidden else {
            log.debug("The address setting didn't change")
            return
        }
        log.notice("Address hiding turned \(public: isHidden ? "on" : "off")")
        await apply()
    }

    /// Stops Tor, as when the app no longer needs the network.
    public func stop() async {
        log.info("Stopping Tor, as asked")
        await client.stop()
    }

    /// The session to send the next request or open the next socket on, and the path it takes.
    ///
    /// - Throws: What ``TorSessions/session()`` throws.
    public func session() async throws(TorError) -> RoutedSession {
        try await sessions.session()
    }

    /// Starts or stops Tor to match the policy and the setting.
    private func apply() async {
        if policy.usesTor(isAddressHidden: setting.isAddressHidden) {
            log.info("Starting Tor, as the policy uses it now")
            await client.start()
        } else {
            log.info("Stopping Tor, as the policy doesn't use it now")
            await client.stop()
        }
    }

    /// The address setting, read by the sessions for every request.
    private final class Setting: Sendable {
        private let value: Mutex<Bool>

        init(_ isAddressHidden: Bool) {
            value = Mutex(isAddressHidden)
        }

        var isAddressHidden: Bool {
            value.withLock { $0 }
        }

        /// Keeps `isAddressHidden` and gives back what was kept before.
        func exchange(_ isAddressHidden: Bool) -> Bool {
            value.withLock { kept in
                defer { kept = isAddressHidden }
                return kept
            }
        }
    }
}
