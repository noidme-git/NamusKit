import Foundation
import NamusKitNostr
import NamusKitPlaces

/// How one feed's area posts are written as Nostr events and read back, and the filters that read an area: the feed's
/// ``AreaEventCodec`` for its body, and the rest of the event, the same for every feed.
///
/// ```swift
/// let mapping = AreaEventMapping(codec: NoticeCodec(), labelNamespace: catalogue.labelNamespace)
/// let unsigned = try mapping.event(for: draft, author: signer.publicKey, createdAt: now)
/// let event = try await unsigned.signed(by: signer)
/// let filters = try mapping.filters(in: cover, matching: query, maximumValuesPerFilter: limits.maxValuesPerFilter)
/// ```
///
/// Around the codec's content and its own tags, which come first, an event carries:
///
/// | The post's | The event's |
/// |---|---|
/// | persistence | its kind, from the codec |
/// | key, when it's replaceable | `["d", key]`, which with the kind and the author makes its address |
/// | scope | `["g", cell]` for each cell of its chain, coarsest first |
/// | topics | `["t", topic]` for each, in order |
/// | labels | `["L", namespace]`, then `["l", label, namespace]` for each, in order (NIP-32) |
/// | expiry | `["expiration", seconds]` (NIP-40) |
///
/// Relays match a tag's value exactly, so a post carries its scope's cell at every length of its chain, and a reader
/// who asks with cells of any of those lengths finds it.
///
/// Pure value code: it doesn't log. What it's given and makes is personal, so the code that calls it logs counts and
/// codes, never cells, topics, labels, keys or bodies.
public struct AreaEventMapping<Codec: AreaEventCodec>: Sendable {
    /// The feed's own content.
    public typealias Body = Codec.Body

    /// The feed's codec, for the event's content and its own tags.
    let codec: Codec
    /// The namespace of the posts' labels.
    let labelNamespace: String
    /// The longest cell a post's scope may hold.
    let maximumScopeLength: Int

    /// Creates the mapping of a feed's posts.
    ///
    /// - Parameters:
    ///   - codec: The feed's codec, for the event's content and its own tags.
    ///   - labelNamespace: The NIP-32 namespace the posts' labels are written under: the one the app's catalogue
    ///     names, and when it has none, "ugc", NIP-32's namespace for labels that people choose themselves.
    ///   - maximumScopeLength: The longest cell a post's scope may hold, such as 6, about a kilometre, for anything
    ///     tied to a home; ``Geohash/maximumLength`` by default.
    /// - Precondition: `labelNamespace` isn't empty, and `maximumScopeLength` is from 1 to ``Geohash/maximumLength``.
    public init(codec: Codec, labelNamespace: String = "ugc", maximumScopeLength: Int = Geohash.maximumLength) {
        precondition(!labelNamespace.isEmpty, "A label namespace isn't empty.")
        precondition(
            (1...Geohash.maximumLength).contains(maximumScopeLength),
            "A scope's longest cell is from 1 to \(Geohash.maximumLength) long."
        )
        self.codec = codec
        self.labelNamespace = labelNamespace
        self.maximumScopeLength = maximumScopeLength
    }

    /// The event for `draft`, by `author`, made at `createdAt`, ready to sign: the codec's content and tags, then
    /// the tags of its key, its scope, its topics and labels, and its expiry.
    ///
    /// - Parameters:
    ///   - draft: The post to publish.
    ///   - author: The key that signs it, whose owner is its author.
    ///   - createdAt: When it's made, in whole seconds.
    /// - Throws: What the codec throws for the draft; ``AreaPostError/unsupported`` when the codec's kind for its
    ///   persistence doesn't keep a post that way (an ephemeral kind for an ephemeral post, a regular kind for a
    ///   stored one, an addressable kind for a replaceable one), or is one the codec doesn't read;
    ///   ``AreaPostError/invalid(field:)`` naming `g` when the scope holds a cell longer than the mapping's maximum,
    ///   `d` when the key makes an address too long for a post's, or the tag the codec wrote that only the mapping
    ///   writes.
    public func event(
        for draft: AreaPost<Body>.Draft,
        author: PublicKey,
        createdAt: Date
    ) throws(AreaPostError) -> UnsignedEvent {
        let kind = try codec.kind(for: draft.persistence)
        guard codec.kinds.contains(kind), Self.keeps(draft.persistence, kind: kind) else { throw .unsupported }
        guard draft.scope.cell.length <= maximumScopeLength else { throw .invalid(field: AreaTags.cell.text) }
        let (content, ownTags) = try codec.encode(draft.body)
        if let tag = ownTags.first(where: { AreaTags.reserved.contains($0.name) }) {
            throw .invalid(field: tag.name)
        }
        var tags = ownTags
        if case .replaceable(let key) = draft.persistence {
            let address = Event.Address(kind: kind, author: author, identifier: key.rawValue)
            guard let address, AreaPost<Body>.Address(rawValue: address.tagValue) != nil else {
                throw .invalid(field: AreaTags.key.text)
            }
            tags.append(.identifier(key.rawValue))
        }
        tags += AreaTags.tags(scope: draft.scope, topics: draft.topics, labels: draft.labels, namespace: labelNamespace)
        if let expirationDate = draft.expirationDate {
            tags.append(.expiration(expirationDate))
        }
        return UnsignedEvent(author: author, kind: kind, tags: tags, content: content, createdAt: createdAt)
    }

    /// Whether relays keep events of `kind` as `persistence` says: pass them on unkept for an ephemeral post, keep
    /// each for a stored one, and keep the newest at each address for a replaceable one.
    static func keeps(_ persistence: AreaPost<Body>.Persistence, kind: Event.Kind) -> Bool {
        switch persistence {
        case .ephemeral: kind.isEphemeral
        case .stored: !kind.isEphemeral && !kind.isReplaceable && !kind.isAddressable
        case .replaceable: kind.isAddressable
        }
    }
}
