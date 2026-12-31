import NamusKitNostr

/// How an app writes its listings as Nostr events: their kind, the namespace of their labels, and how large one may be,
/// which the app's relay publishes. The operator's labels are in the namespace its configuration names, as
/// NamusKitModerationNostr's `OperatorFeed` reads them.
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

    /// The namespace the deprecated `moderationNamespace` names, which only the deprecated label writer and reader use.
    let unreadModerationNamespace: String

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
    ///   - relayLimits: What the app's relay publishes of its limits (NIP-11), whose message and content lengths bound
    ///     a listing's event; `RelayLimits.conservative`, which publishes neither, by default.
    /// - Precondition: `kind` is addressable, and the namespace isn't empty.
    public init(
        kind: Event.Kind = .classifiedListing,
        labelNamespace: String = "ugc",
        relayLimits: RelayLimits = .conservative
    ) {
        self.init(kind: kind, labelNamespace: labelNamespace, unreadModerationNamespace: "moderation",
                  relayLimits: relayLimits)
    }

    /// Creates a format with the namespace the deprecated `moderationNamespace` names.
    init(kind: Event.Kind, labelNamespace: String, unreadModerationNamespace: String, relayLimits: RelayLimits) {
        precondition(kind.isAddressable, "A listing's kind must be addressable, from 30000 to 39999.")
        precondition(!labelNamespace.isEmpty && !unreadModerationNamespace.isEmpty, "A label namespace isn't empty.")
        self.kind = kind
        self.labelNamespace = labelNamespace
        self.unreadModerationNamespace = unreadModerationNamespace
        maximumEventBytes = relayLimits.maxMessageLength.map { max(0, $0 - Self.messageFraming) }
            ?? Self.defaultMaximumEventBytes
        maximumContentLength = relayLimits.maxContentLength
    }

    /// The bound on a listing's event when the relay publishes no message length: 32 KiB.
    static let defaultMaximumEventBytes = 32_768

    /// What a message to a relay adds around an event's JSON: `["EVENT",` before it and `]` after.
    static let messageFraming = 10
}
