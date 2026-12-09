import Foundation
import NamusKitCore

/// The URL sessions an app sends its HTTP and WebSocket traffic on, through Tor or directly as a ``RoutingPolicy``
/// says.
///
/// Ask for a session before each request or socket. While the policy wants Tor, the session goes through the Tor
/// client's route, once the client is ready; while it doesn't, the session goes directly. When Tor can't carry the
/// traffic, the policy decides: the default refuses, and ``session()`` throws; a policy that allows the direct route
/// returns a direct session marked ``RoutedSession/Path/directAfterTorFailure(_:)``, never silently.
///
/// ```swift
/// let sessions = TorSessions(client: client, isAddressHidden: { await settings.hidesAddress }, log: log)
/// let (data, _) = try await sessions.session().session.data(from: url)
/// ```
///
/// Sessions are kept and reused, so connections are too: one direct session, and one on the Tor route, made again
/// when the route changes (the old one finishes the tasks it has).
///
/// It logs under "tor.sessions": the path traffic takes when it changes, sessions made and reused, and refusals.
/// Never a URL, a host, or the proxy's address.
public actor TorSessions {
    private let client: any TorClient
    private let policy: RoutingPolicy
    private let isAddressHidden: @Sendable () async -> Bool
    private let isolationKey: String?
    private let configure: @Sendable (URLSessionConfiguration) -> Void
    private let log: Log

    private var directSession: URLSession?
    private var torSession: (route: TorRoute, session: URLSession)?
    /// The path the last session handed out took; nil before the first.
    private var lastPath: RoutedSession.Path?

    /// Creates the sessions.
    ///
    /// - Parameters:
    ///   - client: The Tor client whose route carries traffic that goes through Tor. The sessions never start it.
    ///   - policy: When traffic goes through Tor, and what happens when Tor can't carry it.
    ///   - isAddressHidden: Reads, for every session asked for, whether the person has asked to hide their network
    ///     address. Only a ``RoutingPolicy/Usage/whenAddressHidden`` policy reads it.
    ///   - isolationKey: Keeps the Tor session's traffic on circuits of its own, apart from other sessions (see
    ///     ``TorRoute/makeSessionConfiguration(from:isolationKey:)``); nil by default.
    ///   - configure: Adjusts each session's configuration, which starts ephemeral, before it's made: for example, to
    ///     add `httpAdditionalHeaders` or, in tests, `protocolClasses`. Proxy settings it makes are replaced on the Tor
    ///     session.
    ///   - log: Where the sessions log, under "tor.sessions".
    public init(
        client: some TorClient,
        policy: RoutingPolicy = RoutingPolicy(),
        isAddressHidden: @escaping @Sendable () async -> Bool,
        isolationKey: String? = nil,
        configure: @escaping @Sendable (URLSessionConfiguration) -> Void = { _ in },
        log: Log = .disabled
    ) {
        self.client = client
        self.policy = policy
        self.isAddressHidden = isAddressHidden
        self.isolationKey = isolationKey
        self.configure = configure
        var log = log
        log.category = "tor.sessions"
        self.log = log
    }

    deinit {
        directSession?.finishTasksAndInvalidate()
        torSession?.session.finishTasksAndInvalidate()
    }

    /// The session to send the next request or open the next socket on, and the path it takes.
    ///
    /// While the policy wants Tor and the client is starting, it waits for the client to become ready or fail. It
    /// never starts the client.
    ///
    /// - Throws: The client's ``TorError`` when the policy wants Tor, Tor can't carry the traffic, and the policy
    ///   refuses the direct route; ``TorError/cancelled`` when the waiting task is cancelled, whatever the policy.
    public func session() async throws(TorError) -> RoutedSession {
        let isAddressHidden = await isAddressHidden()
        guard policy.usesTor(isAddressHidden: isAddressHidden) else {
            return hand(direct(), on: .direct)
        }
        let route: TorRoute
        do {
            route = try await client.route()
        } catch .cancelled {
            log.debug("The wait for Tor was cancelled")
            throw .cancelled
        } catch {
            switch policy.onFailure {
            case .refuse:
                log.error("Tor can't carry the traffic: \(error); refused, nothing goes directly")
                throw error
            case .useDirectRoute:
                return hand(direct(), on: .directAfterTorFailure(error))
            }
        }
        return hand(session(on: route), on: .tor)
    }

    // MARK: Sessions

    /// Hands out `session` on `path`, logging when the path differs from the last one handed out.
    private func hand(_ session: URLSession, on path: RoutedSession.Path) -> RoutedSession {
        if lastPath != path {
            lastPath = path
            switch path {
            case .tor:
                log.notice("Traffic goes through Tor")
            case .direct:
                log.notice("Traffic goes directly, as the policy doesn't use Tor now")
            case .directAfterTorFailure(let error):
                log.warning("""
                    Tor can't carry the traffic: \(error); it goes directly, as the policy allows, revealing the \
                    device's address
                    """)
            }
        }
        return RoutedSession(session: session, path: path)
    }

    /// The direct session, made the first time it's needed.
    private func direct() -> URLSession {
        if let directSession {
            log.debug("Reused the direct session")
            return directSession
        }
        let session = URLSession(configuration: baseConfiguration())
        directSession = session
        log.debug("Made the direct session")
        return session
    }

    /// The session on `route`, made again when the route differs from the last one's.
    private func session(on route: TorRoute) -> URLSession {
        if let torSession {
            if torSession.route == route {
                log.debug("Reused the Tor session")
                return torSession.session
            }
            torSession.session.finishTasksAndInvalidate()
            log.debug("The route changed; the old Tor session finishes its tasks")
        }
        let configuration = route.makeSessionConfiguration(from: baseConfiguration(), isolationKey: isolationKey)
        let session = URLSession(configuration: configuration)
        torSession = (route, session)
        log.debug("Made a Tor session")
        return session
    }

    /// An ephemeral configuration, adjusted by the app.
    private func baseConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configure(configuration)
        return configuration
    }
}
