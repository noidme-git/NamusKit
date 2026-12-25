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
        /// How much of a registration's lifetime is left when it's renewed, above 0 and below 1.
        public var lifetimeLeftAtRenewal: Double
        /// The waits before a registration, renewal or removal that failed is tried again.
        public var retry: Backoff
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

    private let registrar: AreaWatchRegistrar
    private let indexing: ListingIndexing
    private let kind: Event.Kind
    private let regions: @Sendable (String) -> AreaCover?
    private let policy: Policy
    /// The clock renewals and tries again wait on.
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log
    private let pushPass: @Sendable (SavedSearch.ID) async throws -> Data
    /// The watches the matcher keeps, by search.
    private var registrations: [SavedSearch.ID: Registration] = [:]
    /// The searches the matcher is to watch, as last synced, in order, each with what it's to watch.
    private var wanted: [(id: SavedSearch.ID, watch: Watch)] = []
    /// The searches whose last request failed: how many times in a row, and when each is tried again.
    private var retries: [SavedSearch.ID: Retry] = [:]
    /// The pass under way, or the last one, which the next waits for.
    private var lastPass: Task<Void, Never>?
    /// The wait for the next renewal or try again.
    private var timer: Task<Void, Never>?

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
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "listings-nostr.alerts"
        self.log = log
        self.pushPass = pushPass
    }

    deinit {
        timer?.cancel()
    }

    /// Brings the matcher's watches up to date with `searches`: registers each that alerts and the matcher can watch,
    /// and unregisters each it watches that's no longer among them, or whose alerts are off.
    public func sync(_ searches: [SavedSearch]) async {
        var wanted: [(id: SavedSearch.ID, watch: Watch)] = []
        for search in searches where !wanted.contains(where: { $0.id == search.id }) {
            if let watch = watch(of: search) {
                wanted.append((search.id, watch))
            }
        }
        self.wanted = wanted
        await runPass()
    }

    // MARK: Passes

    /// Runs a pass over the watches once the one under way has ended, and returns once it has run.
    private func runPass() async {
        let previous = lastPass
        let pass = Task {
            await previous?.value
            await self.reconcile()
        }
        lastPass = pass
        await pass.value
    }

    /// Brings the matcher's watches up to date: unregisters each it keeps that isn't wanted, registers each wanted that
    /// it doesn't keep, and renews each due for it, leaving any whose last request failed until it's due to be tried
    /// again; then waits for the next renewal or try again.
    private func reconcile() async {
        let start = now()
        let wanted = wanted
        let wantedIDs = Set(wanted.map(\.id))
        for id in registrations.keys.sorted(by: { $0.rawValue < $1.rawValue })
        where !wantedIDs.contains(id) && isDue(id, at: start) {
            do throws(AreaPostError) {
                try await registrar.unregister(id.rawValue)
                registrations[id] = nil
                retries[id] = nil
            } catch {
                retry(id, after: error)
            }
        }
        for (id, watch) in wanted where isDue(id, at: start) && needsRegistering(id, at: start) {
            do {
                let pass = try await pushPass(id)
                try await registrar.register(
                    id.rawValue,
                    cover: watch.cover,
                    query: watch.query,
                    kinds: [kind],
                    quietPeriod: watch.quietPeriod,
                    pushPass: pass,
                    lifetime: policy.lifetime
                )
                let date = now()
                registrations[id] = Registration(
                    registered: date,
                    expires: date.addingTimeInterval(policy.lifetime.timeInterval)
                )
                retries[id] = nil
            } catch {
                retry(id, after: error)
            }
        }
        retries = retries.filter { wantedIDs.contains($0.key) || registrations[$0.key] != nil }
        scheduleTimer()
    }

    /// Whether the search `id` may be sent at `date`: its last request didn't fail, or it's due to be tried again.
    private func isDue(_ id: SavedSearch.ID, at date: Date) -> Bool {
        retries[id].map { $0.date <= date } ?? true
    }

    /// Whether the wanted search `id` is to be registered at `date`: the matcher doesn't keep it, it has ended, or it's
    /// due for renewal.
    private func needsRegistering(_ id: SavedSearch.ID, at date: Date) -> Bool {
        guard let registration = registrations[id] else { return true }
        return date >= renewalDate(of: registration)
    }

    /// When `registration` is due for renewal: once the policy's share of its lifetime is left.
    private func renewalDate(of registration: Registration) -> Date {
        let lifetime = registration.expires.timeIntervalSince(registration.registered)
        return registration.expires.addingTimeInterval(-lifetime * policy.lifetimeLeftAtRenewal)
    }

    /// Notes that the request for the search `id` failed with `error`, so it's tried again after the backoff's wait,
    /// or as long as a matcher that rate-limits it asks, when that's longer.
    private func retry(_ id: SavedSearch.ID, after error: any Error) {
        let failures = (retries[id]?.failures ?? 0) + 1
        var wait = policy.retry.delay(afterFailures: failures, randomUnit: Double.random(in: 0..<1))
        if let error = error as? AreaPostError, case .rateLimited(let asked?) = error {
            wait = max(wait, asked)
        }
        retries[id] = Retry(failures: failures, date: now().addingTimeInterval(wait.timeInterval))
    }

    /// Waits for the next renewal or try again, then runs a pass; or waits for nothing when none is due.
    private func scheduleTimer() {
        timer?.cancel()
        timer = nil
        let wantedIDs = Set(wanted.map(\.id))
        let renewals = registrations.compactMap { id, registration in
            wantedIDs.contains(id) && retries[id] == nil ? renewalDate(of: registration) : nil
        }
        guard let next = (renewals + retries.values.map(\.date)).min() else { return }
        let wait = Duration.seconds(max(0, next.timeIntervalSince(now())))
        let stopwatch = stopwatch
        timer = Task { [weak self] in
            do {
                try await stopwatch.sleep(for: wait)
            } catch {
                return
            }
            await self?.runPass()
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

/// A watch the matcher keeps: when it was registered, and when it ends.
private struct Registration: Sendable, Hashable {
    /// When the matcher took it.
    let registered: Date
    /// When the matcher drops it, unless it's renewed.
    let expires: Date
}

/// A search whose last request failed.
private struct Retry: Sendable, Hashable {
    /// How many of its requests in a row have failed.
    let failures: Int
    /// When it's tried again.
    let date: Date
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
