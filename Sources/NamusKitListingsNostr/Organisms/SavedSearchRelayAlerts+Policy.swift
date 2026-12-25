import NamusKitCore
import NamusKitListings
import NamusKitPlaces
import NamusKitPlacesNostr

// How the alerts' watches are made and kept.
extension SavedSearchRelayAlerts {
    /// How watches are made and kept.
    public struct Policy: Sendable, Hashable {
        /// How long each registration lasts, up to the matcher's 30 days (`AreaWatchRegistrar.maximumLifetime`).
        public var lifetime: Duration
        /// How much of a registration's lifetime is left when it's renewed, above 0 and below 1.
        public var lifetimeLeftAtRenewal: Double
        /// The waits before a registration, renewal or removal that failed is tried again.
        public var retry: Backoff
        /// How often each frequency of alerts lets the matcher alert: the least time between two alerts of a search,
        /// as the app's `ListingCenter` checks its searches.
        public var schedule: SavedSearchSchedule
        /// The most cells a search's area is watched with.
        public var cellBudget: Int
        /// The length of the cell a search's point is snapped to before its area is covered: the matcher learns the
        /// point no closer than that cell, about 1.2 by 0.6 km at length 6.
        public var snappingLength: Int

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - lifetime: How long each registration lasts: 30 days by default, the most a matcher keeps one.
        ///   - lifetimeLeftAtRenewal: How much of a registration's lifetime is left when it's renewed: a quarter by
        ///     default, so a 30-day watch is renewed after 22 and a half days.
        ///   - retry: The waits before a failed request is tried again: a minute, then twice as long each time, up to
        ///     6 hours, each up to half of it shorter at random, so devices that failed together try again apart.
        ///   - schedule: How often each frequency of alerts lets the matcher alert: `SavedSearchSchedule.standard` by
        ///     default.
        ///   - cellBudget: The most cells a search's area is watched with: `AreaCover.defaultBudget` by default.
        ///   - snappingLength: The length of the cell a search's point is snapped to: 6 by default.
        /// - Precondition: `lifetime` is above zero and no longer than `AreaWatchRegistrar.maximumLifetime`,
        ///   `lifetimeLeftAtRenewal` is above 0 and below 1, and `snappingLength` is from 1 to `Geohash.maximumLength`.
        public init(
            lifetime: Duration = AreaWatchRegistrar.maximumLifetime,
            lifetimeLeftAtRenewal: Double = 0.25,
            retry: Backoff = Backoff(initialDelay: .seconds(60), maximumDelay: .seconds(6 * 3_600)),
            schedule: SavedSearchSchedule = .standard,
            cellBudget: Int = AreaCover.defaultBudget,
            snappingLength: Int = 6
        ) {
            precondition(
                lifetime > .zero && lifetime <= AreaWatchRegistrar.maximumLifetime,
                "A watch lasts more than no time, and no longer than a matcher keeps one."
            )
            precondition(
                lifetimeLeftAtRenewal > 0 && lifetimeLeftAtRenewal < 1,
                "A watch is renewed while some of its lifetime, but not all of it, is left."
            )
            precondition((1...Geohash.maximumLength).contains(snappingLength), "A cell's length is from 1 to 12.")
            self.lifetime = lifetime
            self.lifetimeLeftAtRenewal = lifetimeLeftAtRenewal
            self.retry = retry
            self.schedule = schedule
            self.cellBudget = cellBudget
            self.snappingLength = snappingLength
        }

        /// The policy an app uses unless it chooses its own: the defaults above.
        public static let standard = Policy()
    }
}
