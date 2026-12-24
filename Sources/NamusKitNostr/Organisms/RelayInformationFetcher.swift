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
/// nothing else, so a client keeps to limits any relay accepts. The answer's `Date` header gives the relay's clock
/// offset, which a client adds to its own time to date events as the relay judges them.
///
/// Each relay's answer is kept for `lifetime`, a day by default, timed on the clock the fetcher is given, so asking
/// again within it sends nothing; a failure isn't kept, so the next ask tries again.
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

    /// What a relay answered: what its document says, if it can be read, and when it was, by both clocks.
    private struct Answer: Sendable {
        let information: RelayInformation?
        let serverDate: Date?
        let receivedDate: Date
    }

    /// Makes a client for one relay's HTTP form, on the route, clock and log the fetcher was given.
    private let makeClient: @Sendable (URL) -> APIClient
    private let lifetime: Duration
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log
    /// Each relay's information, by the URL it was read at, and the time on the clock it was read.
    private var kept: [URL: (information: RelayInformation, readAt: Duration)] = [:]

    /// Creates a fetcher.
    ///
    /// - Parameters:
    ///   - route: The network route requests take; a direct route of the fetcher's own by default.
    ///   - lifetime: How long a relay's answer is kept before it's asked again: a day by default.
    ///   - clock: The clock that times how long answers are kept, and retries and timeouts.
    ///   - now: The device's time, which the `Date` header of an answer is measured against.
    ///   - log: Where the fetcher logs, under "nostr.relay-information", what it reads and what fails, with each
    ///     relay's URL redacted; its requests log under "api".
    public init(
        route: some NetworkRoute = DirectRoute(),
        lifetime: Duration = .seconds(86_400),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        makeClient = { baseURL in
            APIClient(baseURL: baseURL, route: route, clock: clock, log: log)
        }
        self.lifetime = lifetime
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "nostr.relay-information"
        self.log = log
    }

    /// The information `relay` publishes about itself.
    ///
    /// - Parameter relay: The relay's `wss` or `ws` URL, as a pool connects to it.
    /// - Returns: What the relay says, each limit it leaves out at its fallback, as it answered within the fetcher's
    ///   lifetime.
    /// - Throws: `APIError.invalidURL` for a URL that isn't a relay's, before anything is sent; otherwise how the
    ///   request failed, as NamusKitAPI's `APIError` says, such as `unacceptableStatus` for a relay that answers 404.
    public func information(for relay: URL) async throws(APIError) -> RelayInformation {
        guard let address = Self.httpForm(of: relay) else {
            log.warning("Didn't fetch a relay's information: its URL isn't a ws or wss URL with a host")
            throw .invalidURL
        }
        if let entry = kept[address], stopwatch.elapsed - entry.readAt < lifetime {
            log.debug("\(redacted: relay.absoluteString)'s information came from the cache")
            return entry.information
        }
        let now = now
        var endpoint = Endpoint<Answer>(path: "", headers: ["Accept": "application/nostr+json"]) { body, response in
            let date = response.value(forHTTPHeaderField: "Date").flatMap { try? Date.HTTPFormatStyle().parse($0) }
            return Answer(information: RelayInformation(document: body), serverDate: date, receivedDate: now())
        }
        endpoint.maximumResponseBytes = Self.maximumDocumentBytes
        let answer: Answer
        do throws(APIError) {
            answer = try await makeClient(address).send(endpoint)
        } catch {
            log.warning("Couldn't fetch \(redacted: relay.absoluteString)'s information: \(error)")
            throw error
        }
        var information = answer.information ?? RelayInformation()
        if answer.information == nil {
            log.warning("""
                \(redacted: relay.absoluteString) answered with no information document that can be read: keeping \
                to the conservative limits
                """)
        } else {
            log.info("Read \(redacted: relay.absoluteString)'s information: \(information.supportedNIPs.count) NIP(s)")
        }
        information.serverDate = answer.serverDate
        information.clockOffset = answer.serverDate.map { .seconds($0.timeIntervalSince(answer.receivedDate)) }
        kept[address] = (information, stopwatch.elapsed)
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
        components.percentEncodedHost = components.percentEncodedHost?.lowercased()
        components.fragment = nil
        return components.url
    }
}
