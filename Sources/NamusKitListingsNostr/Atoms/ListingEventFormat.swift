import NamusKitNostr

/// How an app writes its listings as Nostr events: their kind, the namespaces of their labels and of its moderators'
/// labels, and how large one may be, which the app's relay publishes.
///
/// Every reader of the app's listings uses the same format: a listing is found only by a reader that asks for its kind.
///
/// ```swift
/// let format = ListingEventFormat()                                      // NIP-99's classified listings, 32 KiB
/// let limits = await pool.information(for: relay)?.limits ?? .conservative
/// let fitted = ListingEventFormat(relayLimits: limits)                   // as large as the relay takes
/// ```
public struct ListingEventFormat: Sendable, Hashable {
    /// The listings' kind: an addressable one, so each listing is one event its owner replaces. NIP-99's classified
    /// listing, `Event.Kind.classifiedListing` (30402), by default.
    public let kind: Event.Kind

    /// The NIP-32 namespace of the labels a listing is filed under, such as its price's bands: the one the
    /// marketplace's catalogue names, and "ugc" by default, NIP-32's namespace for labels people choose themselves.
    public let labelNamespace: String

    /// The NIP-32 namespace of the labels moderators publish about listings (kind 1985): "moderation" by default.
    public let moderationNamespace: String

    /// The most bytes a listing's signed event may take as JSON: as much as the relay's published
    /// `max_message_length` leaves once the message's own framing is counted, or 32 KiB when it publishes none.
    public let maximumEventBytes: Int

    /// The most characters, counted as Unicode code points, a listing's details may hold: the relay's published
    /// `max_content_length`; nil when it publishes none.
    public let maximumContentLength: Int?

    /// Creates a format.
    ///
    /// - Parameters:
    ///   - kind: The listings' kind: an addressable one, from 30000 to 39999; `.classifiedListing` by default.
    ///   - labelNamespace: The namespace of the labels listings are filed under; "ugc" by default.
    ///   - moderationNamespace: The namespace of the moderators' labels; "moderation" by default.
    ///   - relayLimits: What the app's relay publishes of its limits (NIP-11), whose message and content lengths bound
    ///     a listing's event; `RelayLimits.conservative`, which publishes neither, by default.
    /// - Precondition: `kind` is addressable, and the namespaces aren't empty.
    public init(
        kind: Event.Kind = .classifiedListing,
        labelNamespace: String = "ugc",
        moderationNamespace: String = "moderation",
        relayLimits: RelayLimits = .conservative
    ) {
        precondition(kind.isAddressable, "A listing's kind must be addressable, from 30000 to 39999.")
        precondition(!labelNamespace.isEmpty && !moderationNamespace.isEmpty, "A label namespace isn't empty.")
        self.kind = kind
        self.labelNamespace = labelNamespace
        self.moderationNamespace = moderationNamespace
        maximumEventBytes = relayLimits.maxMessageLength.map { max(0, $0 - Self.messageFraming) }
            ?? Self.defaultMaximumEventBytes
        maximumContentLength = relayLimits.maxContentLength
    }

    /// The bound on a listing's event when the relay publishes no message length: 32 KiB.
    static let defaultMaximumEventBytes = 32_768

    /// What a message to a relay adds around an event's JSON: `["EVENT",` before it and `]` after.
    static let messageFraming = 10
}
