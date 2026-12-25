import CryptoKit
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

    /// What registers and unregisters the watches with the matcher.
    let registrar: AreaWatchRegistrar
    /// How the marketplace files its listings: what a search is narrowed by.
    let indexing: ListingIndexing
    /// The listings' kind.
    private let kind: Event.Kind
    /// The cells of a region a search names by its code.
    let regions: @Sendable (String) -> AreaCover?
    /// How watches are made and kept.
    let policy: Policy
    /// Where the registrations are kept, so a relaunch goes on from them.
    let store: any KeyValueStore
    /// The key they're kept under.
    let storeKey: String
    /// The clock renewals and tries again wait on.
    private let stopwatch: Stopwatch
    /// The device's time, which registrations are dated by.
    private let now: @Sendable () -> Date
    /// Where the alerts write what happens.
    let log: Log
    /// The app's sealed push pass for a search's watch.
    private let pushPass: @Sendable (SavedSearch.ID) async throws -> Data
    /// The watches the matcher keeps, by search, as kept in the store once read.
    var registrations: [SavedSearch.ID: Registration] = [:]
    /// Whether the store's registrations have been read: once, by the first pass.
    var hasRead = false
    /// Whether the data wipe's step is withdrawing the watches: no pass runs meanwhile.
    var isWithdrawing = false
    /// The searches the matcher is to watch, as last synced, in order, each with what it's to watch.
    var wanted: [(id: SavedSearch.ID, watch: Watch)] = []
    /// The searches whose last request failed: how many times in a row, and when each is tried again.
    var retries: [SavedSearch.ID: Retry] = [:]
    /// The pass under way, or the last one, which the next waits for.
    var lastPass: Task<Void, Never>?
    /// The wait for the next renewal or try again.
    var timer: Task<Void, Never>?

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
        precondition(!storeKey.isEmpty, "The registrations are kept under a key.")
        self.registrar = registrar
        self.indexing = indexing
        self.kind = kind
        self.regions = regions
        self.policy = policy
        self.store = store
        self.storeKey = storeKey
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
        guard !isWithdrawing else {
            log.notice("Didn't sync: the watches are being withdrawn")
            return
        }
        var wanted: [(id: SavedSearch.ID, watch: Watch)] = []
        var seen: Set<SavedSearch.ID> = []
        var everywhere = 0
        for search in searches where seen.insert(search.id).inserted {
            if let watch = watch(of: search) {
                wanted.append((search.id, watch))
            } else if search.alerts != .off {
                everywhere += 1
            }
        }
        if everywhere > 0 {
            log.debug("Left out \(everywhere) saved search(es) of everywhere, which no matcher watches")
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
    /// it doesn't keep, has changed, or is due for renewal, leaving any whose last request failed until it's due to be
    /// tried again; then waits for the next renewal or try again.
    private func reconcile() async {
        guard !isWithdrawing else { return }
        readIfNeeded()
        let start = now()
        let wanted = wanted
        let wantedIDs = Set(wanted.map(\.id))
        var unregistered = 0
        for id in registrations.keys.sorted(by: { $0.rawValue < $1.rawValue })
        where !wantedIDs.contains(id) && isDue(id, at: start) && !isWithdrawing {
            do throws(AreaPostError) {
                try await registrar.unregister(id.rawValue)
                registrations[id] = nil
                retries[id] = nil
                save()
                unregistered += 1
            } catch {
                retry(id, after: error)
            }
        }
        var registered = 0
        var again = 0
        for (id, watch) in wanted where isDue(id, at: start) && !isWithdrawing {
            if let taken = await keepUpToDate(id, watching: watch, at: start) {
                registered += 1
                again += taken == .again ? 1 : 0
            }
        }
        if registered + unregistered > 0 {
            log.info("Registered \(registered) watch(es), \(again) of them again, and unregistered \(unregistered)")
        }
        retries = retries.filter { wantedIDs.contains($0.key) || registrations[$0.key] != nil }
        scheduleTimer()
    }

    /// Registers the wanted search `id` to watch `watch` when the matcher doesn't keep it as it is now, with the pass
    /// the app gives now, or it's due for renewal at `date`. A pass the app can't give just now leaves a watch the
    /// matcher keeps as it is, unless it's due; one it can't give for a watch that is due is tried again later. A
    /// watch the matcher keeps as it is owes nothing, so no try again is left waiting for it.
    ///
    /// - Returns: Which registration of the search the matcher took, or nil when it took none.
    private func keepUpToDate(_ id: SavedSearch.ID, watching watch: Watch, at date: Date) async -> Taken? {
        let digest = watch.digest(kind: kind)
        let registration = registrations[id]
        let needsSending = registration.map { $0.watch != digest || date >= renewalDate(of: $0) } ?? true
        let pass: Data
        do {
            pass = try await pushPass(id)
        } catch {
            if needsSending {
                retry(id, after: error, from: "The app gave no pass for a watch that's due")
            } else {
                retries[id] = nil
                log.debug("The app gave no pass, so a watch is kept as it is: \(error)")
            }
            return nil
        }
        let passDigest = Data(SHA256.hash(data: pass))
        guard needsSending || registration?.pass != passDigest else {
            retries[id] = nil
            return nil
        }
        do throws(AreaPostError) {
            try await registrar.register(
                id.rawValue,
                cover: watch.cover,
                query: watch.query,
                kinds: [kind],
                quietPeriod: watch.quietPeriod,
                pushPass: pass,
                lifetime: policy.lifetime
            )
            let registered = now()
            registrations[id] = Registration(
                watch: digest,
                pass: passDigest,
                registered: registered,
                expires: registered.addingTimeInterval(policy.lifetime.timeInterval)
            )
            retries[id] = nil
            save()
            return registration == nil ? .first : .again
        } catch {
            retry(id, after: error)
            return nil
        }
    }

    /// Whether the search `id` may be sent at `date`: its last request didn't fail, or it's due to be tried again.
    private func isDue(_ id: SavedSearch.ID, at date: Date) -> Bool {
        retries[id].map { $0.date <= date } ?? true
    }

    /// When `registration` is due for renewal: once the policy's share of its lifetime is left.
    private func renewalDate(of registration: Registration) -> Date {
        let lifetime = registration.expires.timeIntervalSince(registration.registered)
        return registration.expires.addingTimeInterval(-lifetime * policy.lifetimeLeftAtRenewal)
    }

    /// Notes that what was due for the search `id` failed with `error`, so it's tried again after the backoff's wait,
    /// or as long as a matcher that rate-limits it asks, when that's longer, and logs it as `what` failed.
    private func retry(
        _ id: SavedSearch.ID,
        after error: any Error,
        from what: StaticString = "A request to the matcher failed"
    ) {
        let failures = (retries[id]?.failures ?? 0) + 1
        var wait = policy.retry.delay(afterFailures: failures, randomUnit: Double.random(in: 0..<1))
        if let error = error as? AreaPostError, case .rateLimited(let asked?) = error {
            wait = max(wait, asked)
        }
        retries[id] = Retry(failures: failures, date: now().addingTimeInterval(wait.timeInterval))
        log.warning("\(public: what.description): \(error); it's tried again in \(wait)")
    }

    /// Waits for the next renewal or try again, then runs a pass; or waits for nothing when none is due.
    private func scheduleTimer() {
        timer?.cancel()
        timer = nil
        guard !isWithdrawing else { return }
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

    // MARK: Records

    /// Which registration of a search the matcher took.
    enum Taken {
        /// Its first, of a search it didn't keep.
        case first
        /// Another, of a search it kept: a renewal, or a changed watch or pass.
        case again
    }

    /// A watch the matcher keeps, as the alerts keep it: digests of what it was sent, never the watch itself, and
    /// when it was registered and ends.
    struct Registration: Codable, Sendable, Hashable {
        /// The SHA-256 of what the watch asked for, but its pass: what tells a changed search.
        let watch: Data
        /// The SHA-256 of the pass it carried: what tells a new pass.
        let pass: Data
        /// When the matcher took it.
        let registered: Date
        /// When the matcher drops it, unless it's renewed.
        let expires: Date
    }

    /// A search whose last request failed.
    struct Retry: Sendable, Hashable {
        /// How many of its requests in a row have failed.
        let failures: Int
        /// When it's tried again.
        let date: Date
    }
}
