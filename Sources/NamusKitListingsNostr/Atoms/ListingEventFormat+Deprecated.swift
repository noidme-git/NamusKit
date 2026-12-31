import NamusKitNostr

// The moderators' namespace a format named in 0.1.0, kept for one minor: the operator's namespace comes from its
// configuration now, given to NamusKitModerationNostr's `OperatorFeed` and NamusKitModeration's `VisibilityPolicy`.
extension ListingEventFormat {
    /// The NIP-32 namespace of the labels moderators published about listings (kind 1985), "moderation" by default,
    /// which only the codec's deprecated label writer and reader use.
    @available(*, deprecated, message: "Name the operator's namespace in its OperatorFeed and VisibilityPolicy.")
    public var moderationNamespace: String {
        unreadModerationNamespace
    }

    /// Creates a format with the namespace of the moderators' labels, which only the codec's deprecated label writer
    /// and reader use.
    ///
    /// - Parameters:
    ///   - kind: The listings' kind: an addressable one, from 30000 to 39999; `.classifiedListing` by default.
    ///   - labelNamespace: The namespace of the labels listings are filed under; "ugc" by default.
    ///   - moderationNamespace: The namespace of the moderators' labels.
    ///   - relayLimits: What the app's relay publishes of its limits (NIP-11); `RelayLimits.conservative` by default.
    /// - Precondition: `kind` is addressable, and the namespaces aren't empty.
    @available(*, deprecated, message: "Name the operator's namespace in its OperatorFeed and VisibilityPolicy.")
    public init(
        kind: Event.Kind = .classifiedListing,
        labelNamespace: String = "ugc",
        moderationNamespace: String,
        relayLimits: RelayLimits = .conservative
    ) {
        self.init(
            kind: kind, labelNamespace: labelNamespace, unreadModerationNamespace: moderationNamespace,
            relayLimits: relayLimits
        )
    }
}
