import Foundation
import NamusKitAPI
import NamusKitCore

/// A Tor client wired to a "private" switch, such as a "hide my address" setting: Tor runs only while the switch is
/// on, and ``route`` sends requests through Tor while it's on and directly while it's off.
///
/// ```swift
/// let network = PrivateNetwork(
///     client: EmbeddedTorClient(engine: engine, dataDirectory: directory, log: log),
///     isPrivate: { await settings.isPrivate },
///     log: log
/// )
/// await network.apply()  // once the app runs, and after every change of the switch
///
/// let api = APIClient(baseURL: baseURL, route: network.route, log: log)
/// let sockets = URLSessionWebSocketConnector(route: network.route, log: log)
/// ```
///
/// ``route`` is a `SwitchableRoute` over the direct route and a ``TorRoute``: it reads the switch for every request
/// and, while the switch is on, never sends a request directly. A socket reads the switch once, as it opens, so
/// ``apply()`` first has the route signal the change to the sockets that follow it, through the connector's
/// `networkRouteChanges()`: a socket open on the route the switch left closes at once, before Tor starts or stops, and
/// opens again on the new route. Show ``client``'s ``TorClient/stateUpdates()`` to tell the person how Tor is doing.
///
/// It logs under "tor.network": the switch's changes, and Tor started or stopped for them. The Tor route logs under
/// "tor.route" and the switchable route under "api.route".
public actor PrivateNetwork {
    /// The Tor client: watch its state to show how Tor is doing.
    public nonisolated let client: any TorClient
    /// The route requests and sockets take: through Tor while the switch is on, directly while it's off.
    public nonisolated var route: any NetworkRoute {
        switchableRoute
    }

    /// The route, which reads the switch.
    private nonisolated let switchableRoute: SwitchableRoute
    private let log: Log
    /// The switch as last applied; nil before the first time.
    private var appliedSwitch: Bool?
    /// The last change asked for: the next one waits for it, so the client follows the switch in order.
    private var lastChange: Task<Void, Never>?

    /// Creates the wiring. Tor doesn't start until ``apply()``.
    ///
    /// - Parameters:
    ///   - client: The Tor client to run while the switch is on.
    ///   - direct: The route while the switch is off; a `DirectRoute` by default.
    ///   - isolationKey: Keeps the Tor route's traffic on circuits of its own (see ``TorRoute``); nil by default.
    ///   - configure: Adjusts each Tor session's configuration before the route sets its proxy (see ``TorRoute``).
    ///   - isPrivate: Reads the switch from the app's own store, for every request and every ``apply()``.
    ///   - log: Where it logs, under "tor.network"; the routes it makes write under "tor.route" and "api.route".
    public init(
        client: some TorClient,
        direct: some NetworkRoute = DirectRoute(),
        isolationKey: String? = nil,
        configure: @escaping @Sendable (URLSessionConfiguration) -> Void = { _ in },
        isPrivate: @escaping @Sendable () async -> Bool,
        log: Log = .disabled
    ) {
        self.client = client
        switchableRoute = SwitchableRoute(
            direct: direct,
            private: TorRoute(client: client, isolationKey: isolationKey, configure: configure, log: log),
            isPrivate: isPrivate,
            log: log
        )
        var log = log
        log.category = "tor.network"
        self.log = log
    }

    /// Reads the switch, has ``route`` signal the change to the sockets open on the route the switch left, and starts
    /// Tor while it's on or stops it while it's off. Call it once the app runs, and after every change of the switch.
    ///
    /// Calls take effect in the order they're made, each reading the switch when its turn comes, so the client ends
    /// up as the switch was last read. While the switch is on, it also starts a client that has failed again.
    public func apply() async {
        await inOrder { await $0.applySwitch() }
    }

    /// Stops Tor whatever the switch says, as when the app no longer needs the network. The next ``apply()`` follows
    /// the switch again.
    public func stop() async {
        await inOrder { network in
            network.log.info("Stopping Tor, as asked")
            await network.client.stop()
        }
    }

    /// Runs `change` once every change asked for before it has finished.
    private func inOrder(_ change: @escaping @Sendable (isolated PrivateNetwork) async -> Void) async {
        let previous = lastChange
        let task = Task {
            await previous?.value
            await change(self)
        }
        lastChange = task
        await task.value
    }

    /// Moves the sockets off the route the switch left, then starts or stops Tor to match the switch as it is now.
    private func applySwitch() async {
        let isOn = await switchableRoute.apply()
        if appliedSwitch != isOn {
            appliedSwitch = isOn
            log.notice("The private switch is \(public: isOn ? "on" : "off")")
        } else {
            log.debug("The private switch didn't change")
        }
        if isOn {
            log.info("Starting Tor, as the switch is on")
            await client.start()
        } else {
            log.info("Stopping Tor, as the switch is off")
            await client.stop()
        }
    }
}
