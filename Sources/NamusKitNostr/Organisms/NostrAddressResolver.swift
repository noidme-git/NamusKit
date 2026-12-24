import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitWire

/// Looks up addresses such as `harbour@example.com` (NIP-05): the key a domain lists for a name, and the relays it
/// says to find that key on.
///
/// It asks `https://<domain>/.well-known/nostr.json?name=<name>` through NamusKitAPI's `APIClient`, on the network
/// route the app gives, since a lookup tells the domain who is asking. It follows no redirect, as NIP-05 asks of a
/// client, so only the domain itself can say whose a name is: a redirect's answer fails the lookup.
///
/// A name it finds is kept in the cache for `lifetime`, so asking again within it sends nothing; a name the domain
/// doesn't list is asked again each time. Whether an app shows or checks these addresses at all is the app's choice,
/// and a lookup should come only from a person asking for one, as each tells the domain about them.
///
/// ```swift
/// let resolver = NostrAddressResolver(route: network.route, cache: settings, log: log)
/// guard let address = NostrAddress(typed), let found = try await resolver.resolve(address) else { return }
/// let isTheirs = await resolver.verify(address, is: profile.author)
/// ```
public struct NostrAddressResolver: Sendable {
    /// Makes a client for one domain, on the route, clock and log the resolver was given.
    private let makeClient: @Sendable (URL) -> APIClient
    private let cache: any KeyValueStore
    private let lifetime: TimeInterval
    private let now: @Sendable () -> Date
    private let log: Log

    /// Creates a resolver.
    ///
    /// - Parameters:
    ///   - route: The network route lookups take; a direct route of the resolver's own by default.
    ///   - cache: Where the names found are kept, one entry for each address, under keys that start
    ///     `nostr.address.`, such as the app's settings store.
    ///   - lifetime: How long a name found is kept before it's looked up again: a day by default.
    ///   - clock: The clock that times retries and timeouts.
    ///   - now: Today's date, which dates what the cache keeps.
    ///   - log: Where the resolver logs, under "nostr.addresses", what it looks up and what comes of it, with each
    ///     domain redacted and never a name; its requests log under "api".
    public init(
        route: some NetworkRoute = DirectRoute(),
        cache: any KeyValueStore,
        lifetime: Duration = .seconds(86_400),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        makeClient = { baseURL in
            APIClient(baseURL: baseURL, route: route, clock: clock, log: log)
        }
        self.cache = cache
        self.lifetime = lifetime.timeInterval
        self.now = now
        var log = log
        log.category = "nostr.addresses"
        self.log = log
    }

    /// The key the address's domain lists for its name, and the relays it lists for that key.
    ///
    /// - Parameter address: The address to look up.
    /// - Returns: The key and its relays, only the `wss` and `ws` ones and each once, in the domain's order; `nil` when
    ///   the domain's document doesn't list the name.
    /// - Throws: How the lookup failed, as NamusKitAPI's `APIError` says: `unacceptableStatus` for an answer outside
    ///   2xx, a redirect among them, and `decodingFailed` for a document that isn't NIP-05's, or that lists the name
    ///   for something other than a key in hex.
    public func resolve(_ address: NostrAddress) async throws(APIError) -> (key: PublicKey, relays: [URL])? {
        let cacheKey = "nostr.address.\(address.name)@\(address.domain)"
        if let kept = keptEntry(at: cacheKey) {
            log.debug("A name at \(redacted: address.domain) came from the cache")
            return (kept.key, kept.relays)
        }
        guard let baseURL = URL(string: "https://\(address.domain)/") else { throw .invalidURL }
        var endpoint = Endpoint<Entry?>(
            path: ".well-known/nostr.json",
            query: [URLQueryItem(name: "name", value: address.name)],
            headers: ["Accept": "application/json"]
        ) { body, _ in
            try Entry(document: body, name: address.name)
        }
        endpoint.followsRedirects = false
        let found: Entry?
        do throws(APIError) {
            found = try await makeClient(baseURL).send(endpoint)
        } catch {
            log.warning("Couldn't look up a name at \(redacted: address.domain): \(error)")
            throw error
        }
        guard var found else {
            log.notice("\(redacted: address.domain) doesn't list the name")
            return nil
        }
        found.foundAt = now().timeIntervalSince1970
        if let data = try? JSONEncoder().encode(found) {
            cache.save(data, to: cacheKey)
        }
        log.info("A name at \(redacted: address.domain) gave a key and \(found.relays.count) relay(s)")
        return (found.key, found.relays)
    }

    /// Whether the address's domain lists its name for `key`.
    ///
    /// - Parameters:
    ///   - address: The address someone gives as theirs, such as in their profile.
    ///   - key: Their key.
    /// - Returns: `true` only when the lookup succeeds and gives `key`: `false` when it gives another key, none, or
    ///   fails.
    public func verify(_ address: NostrAddress, is key: PublicKey) async -> Bool {
        let found: PublicKey?
        do throws(APIError) {
            found = try await resolve(address)?.key
        } catch {
            return false
        }
        guard found == key else {
            log.notice("A name at \(redacted: address.domain) isn't the key's")
            return false
        }
        return true
    }

    /// The entry kept at `cacheKey`, if it's there and still within its lifetime; one past it, or dated after now as
    /// when the device's clock went back, is removed.
    private func keptEntry(at cacheKey: String) -> Entry? {
        guard let data = cache.load(cacheKey) else { return nil }
        guard let entry = try? JSONDecoder().decode(Entry.self, from: data),
              (0..<lifetime).contains(now().timeIntervalSince1970 - entry.foundAt) else {
            cache.remove(cacheKey)
            return nil
        }
        return entry
    }
}

extension NostrAddressResolver {
    /// An answer that isn't a NIP-05 document: no `names` object, or a name listed for something other than text.
    private struct NotANamesDocument: Error {}

    /// What a lookup found for one name, as the cache keeps it.
    private struct Entry: Codable, Sendable {
        let key: PublicKey
        let relays: [URL]
        /// When it was found, in seconds since 1970.
        var foundAt: TimeInterval = 0

        /// The entry `document` gives `name`, or `nil` when it doesn't list the name.
        ///
        /// - Throws: `NotANamesDocument`, a `WireError` or a `NostrError` when the document isn't NIP-05's.
        init?(document: Data, name: String) throws {
            guard case .object(let fields) = try JSONValue(parsing: document),
                  case .object(let names) = fields["names"] else {
                throw NotANamesDocument()
            }
            guard let listed = names.first(where: { $0.key.lowercased() == name })?.value else { return nil }
            guard case .string(let hex) = listed else { throw NotANamesDocument() }
            key = try PublicKey(hexEncoded: hex)
            relays = Self.relays(in: fields["relays"], for: hex.lowercased())
        }

        /// The `wss` and `ws` URLs `relays` lists for the key in `hex`, each once, in order.
        private static func relays(in relays: JSONValue?, for hex: String) -> [URL] {
            guard case .object(let byKey) = relays,
                  case .array(let listed) = byKey.first(where: { $0.key.lowercased() == hex })?.value else {
                return []
            }
            var seen = Set<URL>()
            return listed.compactMap { value in
                guard case .string(let text) = value, let url = URL(string: text),
                      ["wss", "ws"].contains(url.scheme?.lowercased()), url.host() != nil,
                      seen.insert(url).inserted else {
                    return nil
                }
                return url
            }
        }
    }
}
