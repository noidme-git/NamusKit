import Foundation
import NamusKitAPI
import NamusKitCore
import Synchronization

/// A private network route through Tor: the requests and sockets it carries go through a Tor client's SOCKS5 proxy,
/// and never any other way.
///
/// Give it to anything that takes a `NetworkRoute`, such as an `APIClient` or a WebSocket connector, alone or as the
/// private side of a `SwitchableRoute`:
///
/// ```swift
/// let route = SwitchableRoute(
///     direct: DirectRoute(),
///     private: TorRoute(client: client, log: log),
///     isPrivate: { await settings.isPrivate }
/// )
/// ```
///
/// Each session it hands out waits for the client while it's starting, and never starts it: start the client when
/// the app needs it (``PrivateNetwork`` does it for a switch). While the client is off or has failed, the route throws
/// `APIError.routeUnavailable` and sends nothing.
///
/// It keeps one session per proxy, so connections are reused, and makes a new one when the proxy moves (the old one
/// finishes the tasks it has). Sessions are made with ``SOCKSProxy/makeSessionConfiguration(from:isolationKey:)``.
///
/// It logs under "tor.route": sessions made and reused, and requests refused while Tor can't carry them, the first of
/// each kind as an error and repeats at debug. Never a URL, a host, or the proxy's address.
public final class TorRoute: PrivateRoute {
    private struct State {
        /// The session handed out last, and the proxy it goes through.
        var current: (proxy: SOCKSProxy, session: URLSession)?
        /// Why the last request was refused, until a session is handed out again.
        var lastRefusal: TorError?
    }

    /// What handing out a session did.
    private enum Handout {
        case reused
        case made
        case replaced(URLSession)
    }

    private let client: any TorClient
    private let isolationKey: String?
    private let configure: @Sendable (URLSessionConfiguration) -> Void
    private let state = Mutex(State())
    private let log: Log

    /// Creates a route through `client`'s proxy.
    ///
    /// - Parameters:
    ///   - client: The Tor client whose proxy carries the requests. The route never starts or stops it.
    ///   - isolationKey: Keeps the route's traffic on Tor circuits of its own, apart from other routes' (see
    ///     ``SOCKSProxy/makeSessionConfiguration(from:isolationKey:)``); nil by default.
    ///   - configure: Adjusts each session's configuration, which starts ephemeral, before the route sets its proxy:
    ///     for example, to add `httpAdditionalHeaders` or, in tests, `protocolClasses`. The proxy and the settings
    ///     that keep nothing between requests are set after it, so it can't change them.
    ///   - log: Where the route logs, under "tor.route".
    public init(
        client: some TorClient,
        isolationKey: String? = nil,
        configure: @escaping @Sendable (URLSessionConfiguration) -> Void = { _ in },
        log: Log = .disabled
    ) {
        self.client = client
        self.isolationKey = isolationKey
        self.configure = configure
        var log = log
        log.category = "tor.route"
        self.log = log
    }

    deinit {
        state.withLock { $0.current?.session }?.finishTasksAndInvalidate()
    }

    /// The session on the client's proxy, once the client is ready.
    ///
    /// - Parameter request: The request about to be sent; every request takes the same proxy.
    /// - Throws: `APIError.routeUnavailable` when the client is off or has failed, or stops or fails while this waits
    ///   for it; `APIError.cancelled` when the waiting task is cancelled.
    public func session(for request: URLRequest) async throws(APIError) -> URLSession {
        let proxy: SOCKSProxy
        do throws(TorError) {
            proxy = try await client.proxy()
        } catch .cancelled {
            log.debug("The wait for Tor was cancelled")
            throw .cancelled
        } catch {
            refuse(error)
            throw .routeUnavailable
        }
        return session(on: proxy)
    }

    // MARK: Sessions

    /// The session on `proxy`, made again when the proxy differs from the last one's.
    private func session(on proxy: SOCKSProxy) -> URLSession {
        let (session, handout, recovered) = state.withLock { state in
            let recovered = state.lastRefusal != nil
            state.lastRefusal = nil
            if let current = state.current, current.proxy == proxy {
                return (current.session, Handout.reused, recovered)
            }
            let configuration = proxy.makeSessionConfiguration(from: baseConfiguration(), isolationKey: isolationKey)
            let session = URLSession(configuration: configuration)
            let handout = state.current.map { Handout.replaced($0.session) } ?? .made
            state.current = (proxy, session)
            return (session, handout, recovered)
        }
        if recovered {
            log.notice("Tor carries requests again")
        }
        switch handout {
        case .reused:
            log.debug("Reused the Tor session")
        case .made:
            log.debug("Made a Tor session")
        case .replaced(let old):
            old.finishTasksAndInvalidate()
            log.debug("The proxy moved; made a new Tor session, and the old one finishes its tasks")
        }
        return session
    }

    /// Logs a refused request: the first for each reason as an error, repeats at debug.
    private func refuse(_ error: TorError) {
        let isRepeat = state.withLock { state in
            defer { state.lastRefusal = error }
            return state.lastRefusal == error
        }
        if isRepeat {
            log.debug("Still refused: \(error)")
        } else {
            log.error("Tor can't carry requests: \(error); refused, nothing goes another way")
        }
    }

    /// An ephemeral configuration that doesn't wait for a network, adjusted by the app.
    private func baseConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configure(configuration)
        return configuration
    }
}
