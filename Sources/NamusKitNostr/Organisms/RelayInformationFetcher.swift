import Foundation
import NamusKitAPI
import NamusKitCore

/// Reads relays' information documents (NIP-11) over the app's network route.
///
/// It asks a relay as NIP-11 says: a `GET` with `Accept: application/nostr+json` to the relay's own URL in its HTTP
/// form, `https` for `wss` and `http` for `ws`. The request goes through NamusKitAPI's `APIClient` on the route the
/// app gives, direct or private, so asking a relay about itself reveals no more than connecting to it does.
///
/// An answer that isn't an information document, such as a web page, gives ``RelayLimits/conservative`` limits and
/// nothing else, so a client keeps to limits any relay accepts.
///
/// ```swift
/// let relays = RelayInformationFetcher(route: network.route, log: log)
/// let information = try await relays.information(for: URL(string: "wss://relay.example.com")!)
/// let filtersPerRequest = information.limits.maxFiltersPerRequest
/// ```
public actor RelayInformationFetcher {
    /// The most bytes an information document may hold: far more than any relay's, so a server can't make the app
    /// read without end.
    static let maximumDocumentBytes = 256 * 1024

    /// Makes a client for one relay's HTTP form, on the route, clock and log the fetcher was given.
    private let makeClient: @Sendable (URL) -> APIClient
    private let now: @Sendable () -> Date
    private let log: Log

    /// Creates a fetcher.
    ///
    /// - Parameters:
    ///   - route: The network route requests take; a direct route of the fetcher's own by default.
    ///   - clock: The clock that times retries and timeouts.
    ///   - now: The device's time, which the `Date` header of an answer is measured against.
    ///   - log: Where the fetcher logs, under "nostr.relay-information", what it reads and what fails, with each
    ///     relay's URL redacted; its requests log under "api".
    public init(
        route: some NetworkRoute = DirectRoute(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        makeClient = { baseURL in
            APIClient(baseURL: baseURL, route: route, clock: clock, log: log)
        }
        self.now = now
        var log = log
        log.category = "nostr.relay-information"
        self.log = log
    }

    /// The information `relay` publishes about itself.
    ///
    /// - Parameter relay: The relay's `wss` or `ws` URL, as a pool connects to it.
    /// - Returns: What the relay says, each limit it leaves out at its fallback.
    /// - Throws: `APIError.invalidURL` for a URL that isn't a relay's, before anything is sent; otherwise how the
    ///   request failed, as NamusKitAPI's `APIError` says, such as `unacceptableStatus` for a relay that answers 404.
    public func information(for relay: URL) async throws(APIError) -> RelayInformation {
        guard let address = Self.httpForm(of: relay) else {
            log.warning("Didn't fetch a relay's information: its URL isn't a ws or wss URL with a host")
            throw .invalidURL
        }
        var endpoint = Endpoint<RelayInformation?>(path: "", headers: ["Accept": "application/nostr+json"]) { body, _ in
            RelayInformation(document: body)
        }
        endpoint.maximumResponseBytes = Self.maximumDocumentBytes
        let read: RelayInformation?
        do throws(APIError) {
            read = try await makeClient(address).send(endpoint)
        } catch {
            log.warning("Couldn't fetch \(redacted: relay.absoluteString)'s information: \(error)")
            throw error
        }
        guard let information = read else {
            log.warning("""
                \(redacted: relay.absoluteString) answered with no information document that can be read: keeping \
                to the conservative limits
                """)
            return RelayInformation()
        }
        log.info("Read \(redacted: relay.absoluteString)'s information: \(information.supportedNIPs.count) NIP(s)")
        return information
    }

    /// The URL to ask `relay` about itself at: its own, in the HTTP scheme its WebSocket scheme stands for.
    static func httpForm(of relay: URL) -> URL? {
        guard var components = URLComponents(url: relay, resolvingAgainstBaseURL: true),
              let host = components.host, !host.isEmpty else {
            return nil
        }
        switch components.scheme?.lowercased() {
        case "wss": components.scheme = "https"
        case "ws": components.scheme = "http"
        default: return nil
        }
        components.fragment = nil
        return components.url
    }
}
