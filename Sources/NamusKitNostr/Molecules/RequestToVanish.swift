import Foundation

/// The relays a request to vanish (NIP-62) asks to forget its author.
public enum VanishScope: Sendable, Hashable {
    /// The relays at these URLs, each a `ws` or `wss` URL named in a `relay` tag. Send the request to them and no
    /// others, as NIP-62 asks of a request that names its relays.
    case relays([URL])

    /// Every relay: the request's one `relay` tag says `ALL_RELAYS`. Send it to as many relays as can be reached.
    case everywhere
}

extension UnsignedEvent {
    /// A request that relays forget `author` (NIP-62, kind 62): that each relay it names deletes every event it holds
    /// by `author`, and the gift wraps sent to them, and takes none of `author`'s events dated before it again.
    ///
    /// It names each relay of `scope` in a `relay` tag, once each and in the order given, or `ALL_RELAYS` for every
    /// relay; a relay it doesn't name ignores it. There's no taking it back: a deletion of it does nothing.
    ///
    /// ```swift
    /// let request = try UnsignedEvent.requestToVanish(
    ///     from: .relays([relayURL]), by: signer.publicKey, createdAt: .now
    /// )
    /// let event = try await signer.sign(request)
    /// ```
    ///
    /// - Parameters:
    ///   - scope: The relays that are to forget `author`.
    ///   - author: Whom they're to forget, who signs the request.
    ///   - reason: Why, for the relays' operators to read; empty by default.
    ///   - createdAt: When the request is made: `author`'s events dated before it go.
    /// - Throws: ``NostrError/invalidRequestToVanish`` when `scope` names no relay, or names something other than a
    ///   relay's `ws` or `wss` URL, such as `ALL_RELAYS`, which would widen the request to every relay.
    public static func requestToVanish(
        from scope: VanishScope,
        by author: PublicKey,
        reason: String = "",
        createdAt: Date
    ) throws(NostrError) -> UnsignedEvent {
        let relays: [String]
        switch scope {
        case .relays(let urls):
            guard !urls.isEmpty, urls.allSatisfy(\.isRelayURL) else { throw .invalidRequestToVanish }
            relays = urls.map(\.absoluteString).uniqued()
        case .everywhere:
            relays = ["ALL_RELAYS"]
        }
        let tags = relays.map { Event.Tag("relay", [$0]) }
        return UnsignedEvent(author: author, kind: .requestToVanish, tags: tags, content: reason, createdAt: createdAt)
    }
}
