import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr

/// Keeps a matcher beside the app's relay watching the person's saved searches that alert, so they hear of new
/// listings while the app is closed.
///
/// Each search whose alerts are on, and whose area the matcher can watch, is registered with the matcher through an
/// `AreaWatchRegistrar`; one removed, or whose alerts are turned off, is unregistered.
public actor SavedSearchRelayAlerts {
    /// How watches are made and kept.
    public struct Policy: Sendable, Hashable {
        /// How long each registration lasts, up to the matcher's 30 days (`AreaWatchRegistrar.maximumLifetime`).
        public var lifetime: Duration
        /// How often each frequency of alerts lets the matcher alert: the least time between two alerts of a search,
        /// as the app's `ListingCenter` checks its searches.
        public var schedule: SavedSearchSchedule
        /// The most cells a search's area is watched with.
        public var cellBudget: Int
        /// The length of the cell a search's point is snapped to before its area is covered.
        public var snappingLength: Int

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - lifetime: How long each registration lasts: 30 days by default, the most a matcher keeps one.
        ///   - schedule: How often each frequency of alerts lets the matcher alert: `SavedSearchSchedule.standard` by
        ///     default.
        ///   - cellBudget: The most cells a search's area is watched with: `AreaCover.defaultBudget` by default.
        ///   - snappingLength: The length of the cell a search's point is snapped to: 6 by default.
        /// - Precondition: `lifetime` is above zero and no longer than `AreaWatchRegistrar.maximumLifetime`, and
        ///   `snappingLength` is from 1 to `Geohash.maximumLength`.
        public init(
            lifetime: Duration = AreaWatchRegistrar.maximumLifetime,
            schedule: SavedSearchSchedule = .standard,
            cellBudget: Int = AreaCover.defaultBudget,
            snappingLength: Int = 6
        ) {
            precondition(
                lifetime > .zero && lifetime <= AreaWatchRegistrar.maximumLifetime,
                "A watch lasts more than no time, and no longer than a matcher keeps one."
            )
            precondition((1...Geohash.maximumLength).contains(snappingLength), "A cell's length is from 1 to 12.")
            self.lifetime = lifetime
            self.schedule = schedule
            self.cellBudget = cellBudget
            self.snappingLength = snappingLength
        }

        /// The policy an app uses unless it chooses its own: the defaults above.
        public static let standard = Policy()
    }

    private let registrar: AreaWatchRegistrar
    private let indexing: ListingIndexing
    private let kind: Event.Kind
    private let regions: @Sendable (String) -> AreaCover?
    private let policy: Policy
    private let log: Log
    private let pushPass: @Sendable (SavedSearch.ID) async throws -> Data
    /// The searches the matcher watches.
    private var registered: Set<SavedSearch.ID> = []

    /// Creates the alerts.
    ///
    /// - Parameters:
    ///   - registrar: The registrar of the matcher's watches.
    ///   - indexing: How the marketplace files its listings.
    ///   - store: Where the registrations are kept.
    ///   - storeKey: The key they're kept under.
    ///   - kind: The listings' kind.
    ///   - regions: The cells of a region a search names by its code.
    ///   - policy: How watches are made and kept.
    ///   - clock: The clock renewals are timed on.
    ///   - now: The device's time.
    ///   - log: Where to write what happens.
    ///   - pushPass: The sealed push pass for a search's watch.
    public init(
        registrar: AreaWatchRegistrar,
        indexing: ListingIndexing,
        store: any KeyValueStore,
        storeKey: String = "listings-nostr.saved-search-alerts",
        kind: Event.Kind = .classifiedListing,
        regions: @escaping @Sendable (String) -> AreaCover? = { code in
            Geohash(rawValue: code).map { AreaCover(cells: [$0]) }
        },
        policy: Policy = .standard,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled,
        pushPass: @escaping @Sendable (SavedSearch.ID) async throws -> Data
    ) {
        self.registrar = registrar
        self.indexing = indexing
        self.kind = kind
        self.regions = regions
        self.policy = policy
        var log = log
        log.category = "listings-nostr.alerts"
        self.log = log
        self.pushPass = pushPass
    }

    /// Brings the matcher's watches up to date with `searches`: registers each that alerts and the matcher can watch,
    /// and unregisters each it watches that's no longer among them, or whose alerts are off.
    public func sync(_ searches: [SavedSearch]) async {
        var wanted: [(search: SavedSearch, watch: Watch)] = []
        for search in searches where !wanted.contains(where: { $0.search.id == search.id }) {
            if let watch = watch(of: search) {
                wanted.append((search, watch))
            }
        }
        let wantedIDs = Set(wanted.map(\.search.id))
        for id in registered.subtracting(wantedIDs).sorted(by: { $0.rawValue < $1.rawValue }) {
            do {
                try await registrar.unregister(id.rawValue)
                registered.remove(id)
            } catch {
                log.warning("Couldn't unregister a watch: \(error)")
            }
        }
        for (search, watch) in wanted where !registered.contains(search.id) {
            do {
                let pass = try await pushPass(search.id)
                try await registrar.register(
                    search.id.rawValue,
                    cover: watch.cover,
                    query: watch.query,
                    kinds: [kind],
                    quietPeriod: watch.quietPeriod,
                    pushPass: pass,
                    lifetime: policy.lifetime
                )
                registered.insert(search.id)
            } catch {
                log.warning("Couldn't register a watch: \(error)")
            }
        }
    }

    /// What the matcher watches for `search`: its area's cells, the topic and labels a search for it is narrowed by,
    /// and the least time between two alerts; nil when its alerts are off, or it searches everywhere, which no matcher
    /// watches.
    private func watch(of search: SavedSearch) -> Watch? {
        guard let quietPeriod = policy.schedule.interval(for: search.alerts) else { return nil }
        let cover: AreaCover
        switch search.query.area {
        case .around(let center, let radius):
            cover = AreaCover(
                Region(center: center, radius: radius),
                budget: policy.cellBudget,
                snappingTo: policy.snappingLength
            )
        case .region(let code):
            cover = regions(code) ?? .everywhere
        case nil:
            cover = .everywhere
        }
        guard !cover.isEverywhere else { return nil }
        return Watch(cover: cover, query: indexing.narrowing(of: search.query), quietPeriod: quietPeriod)
    }
}

/// What a matcher watches for a saved search, but for the push pass, which the app gives as each watch is sent.
private struct Watch: Sendable, Hashable {
    /// The cells a listing must be filed in one of.
    let cover: AreaCover
    /// The topics and labels a listing must have one of.
    let query: AreaPostQuery
    /// The least time between two alerts.
    let quietPeriod: Duration
}
