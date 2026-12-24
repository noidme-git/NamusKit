import NamusKitNostr

/// How an app writes its listings as Nostr events: their kind, the geohash lengths they're found by, how long one
/// lasts, and once sold, the label namespaces, and how large an event may be.
///
/// Every reader of the app's listings uses the same format: a listing is found only by a reader that asks for its kind
/// and one of its cells' lengths.
///
/// ```swift
/// let format = ListingEventFormat()                              // NIP-99's classified listings, found at 3 to 5
/// let finer = ListingEventFormat(geohashLengths: 3...6)          // also found by cells about a kilometre across
/// ```
public struct ListingEventFormat: Sendable, Hashable {
    /// The listings' kind: an addressable one, so each listing is one event its owner replaces. NIP-99's classified
    /// listing, `Event.Kind.classifiedListing` (30402), by default.
    public let kind: Event.Kind

    /// The lengths of the geohash cells a listing is tagged with, from the middle of its place: a search finds it by
    /// a cell of any of them. 3 to 5 by default, cells from about 156 km to about 5 km across, so a listing never
    /// tells more than its neighbourhood, even mirrored to relays the app can't take it back from.
    public let geohashLengths: ClosedRange<Int>

    /// How long a listing lasts once it's posted or renewed, written as its NIP-40 expiry: 30 days by default.
    public let lifetime: Duration

    /// How long a listing lasts at most once it's sold, written as its NIP-40 expiry, so a relay that keeps it after
    /// its deletion drops it then: 7 days by default.
    public let soldLifetime: Duration

    /// The NIP-32 namespace of the labels a listing carries about itself, such as "negotiable": "listing" by default.
    public let labelNamespace: String

    /// The NIP-32 namespace of the labels moderators publish about listings (kind 1985): "moderation" by default.
    public let moderationNamespace: String

    /// The most bytes a listing's signed event may take as JSON, which the relays' own limit must allow: 32 KiB by
    /// default.
    public let maximumEventBytes: Int

    /// Creates a format.
    ///
    /// - Parameters:
    ///   - kind: The listings' kind: an addressable one, from 30000 to 39999; `.classifiedListing` by default.
    ///   - geohashLengths: The lengths of the cells a listing is tagged with, within 1...12; 3 to 5 by default.
    ///   - lifetime: How long a listing lasts once posted or renewed; 30 days by default.
    ///   - soldLifetime: How long a listing lasts at most once sold; 7 days by default.
    ///   - labelNamespace: The namespace of a listing's labels about itself.
    ///   - moderationNamespace: The namespace of the moderators' labels.
    ///   - maximumEventBytes: The most bytes a listing's event may take.
    /// - Precondition: `kind` is addressable, and `geohashLengths` is within 1...12.
    public init(
        kind: Event.Kind = .classifiedListing,
        geohashLengths: ClosedRange<Int> = 3...5,
        lifetime: Duration = .seconds(30 * 86_400),
        soldLifetime: Duration = .seconds(7 * 86_400),
        labelNamespace: String = "listing",
        moderationNamespace: String = "moderation",
        maximumEventBytes: Int = 32_768
    ) {
        precondition(kind.isAddressable, "A listing's kind must be addressable, from 30000 to 39999.")
        precondition(geohashLengths.lowerBound >= 1 && geohashLengths.upperBound <= 12, "Geohashes are 1 to 12 long.")
        self.kind = kind
        self.geohashLengths = geohashLengths
        self.lifetime = lifetime
        self.soldLifetime = soldLifetime
        self.labelNamespace = labelNamespace
        self.moderationNamespace = moderationNamespace
        self.maximumEventBytes = maximumEventBytes
    }
}
