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
/// Give the alerts the person's saved searches each time they change, and add their step to the app's data wipe:
///
/// ```swift
/// let alerts = SavedSearchRelayAlerts(
///     registrar: AreaWatchRegistrar(endpoint: matcherURL, signer: LocalSigner(watchesKey), labelNamespace: "ugc"),
///     indexing: indexing,
///     store: settings,
///     policy: .init(schedule: center.policy.alertSchedule),
///     log: log,
///     pushPass: { _ in try await matcherPass() }
/// )
/// alerts.register(into: &registry)
///
/// // In a task that runs as long as the app does:
/// for await snapshot in center.snapshots() {
///     await alerts.sync(snapshot.savedSearches)
/// }
/// ```
///
/// Each search whose alerts are on is registered with the matcher through the `AreaWatchRegistrar`, and one removed,
/// or whose alerts are turned off, is unregistered. A watch holds only what the matcher's filter needs:
///
/// - **Its area's cells**, the cells a search reading pages reads, as
///   `ListingIndexing.cover(of:budget:snappingTo:regions:)` gives them: around a point, covered from the point's cell
///   at the policy's ``Policy/snappingLength`` with up to ``Policy/cellBudget`` cells; in a region, its cell, when its
///   code is a cell listings are filed in, of length 3 to 6. A search of everywhere, or of any other region, isn't
///   watched, since no matcher watches everywhere.
/// - **What narrows it.** Its category's topic and the labels of the price bands it reaches, as
///   `ListingIndexing.narrowing(of:)` gives them, which a search reading pages asks a backend for too.
/// - **Its frequency.** The least time between two alerts, from the policy's ``Policy/schedule``.
/// - The listings' kind, the app's sealed push pass, and an end, at most 30 days on.
///
/// The search's name, its words, its attributes and its exact prices stay on the device. The matcher's push says only
/// how many new listings matched; the app checks the search on the device, with `ListingCenter.checkSavedSearches()`,
/// and tells the person in its own words.
///
/// Each watch is registered again before it ends, once a quarter of its lifetime is left by default
/// (``Policy/lifetimeLeftAtRenewal``), and when the search or the app's pass for it changes. A request that fails is
/// tried again after the policy's ``Policy/retry`` backoff, or as long as a matcher that rate-limits it asks; a watch
/// that ended meanwhile is registered again. The registrations are kept in the app's store, as digests of what each
/// watch was sent and when it ends, never the watch or its pass, so a relaunch goes on from them and registers
/// nothing twice. The data wipe's step withdraws every watch (``register(into:timeLimit:)``).
///
/// The alerts write under "listings-nostr.alerts" counts and outcomes only: never a search's name, area, category,
/// prices or identifier, nor a pass. <doc:ListingsOverNostr#Alerts-while-the-app-is-closed> says what the matcher
/// learns, and how to set the alerts up.
public actor SavedSearchRelayAlerts {
    /// What registers and unregisters the watches with the matcher.
    let registrar: AreaWatchRegistrar
    /// How the marketplace files its listings: what a search is narrowed by.
    let indexing: ListingIndexing
    /// The listings' kind.
    private let kind: Event.Kind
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
    /// Whether the data wipe's step has started withdrawing the watches: from then on no pass runs and none renews,
    /// for good, so nothing registers a watch again. A wipe left pending resumes at the next launch, with new alerts.
    var isWithdrawn = false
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
    ///   - registrar: The registrar of the matcher's watches, with the marketplace's label namespace, the format's
    ///     `ListingEventFormat/labelNamespace`, a key of the watches' own, so they share no key with the person's
    ///     posts, and the app's private network route when the app hides the device's address.
    ///   - indexing: How the marketplace files its listings: the one its service is configured with.
    ///   - store: Where the registrations are kept: give the alerts a store only the app can read.
    ///   - storeKey: The key they're kept under. They're the registrations of one matcher: an app that moves its alerts
    ///     to another matcher gives them a new key, so each watch is registered there at once rather than as it falls
    ///     due for renewal, up to 22 and a half days later. The old matcher's watches end with their lifetime.
    ///   - kind: The listings' kind: the format's `ListingEventFormat/kind`, a classified listing (30402) by default.
    ///   - policy: How watches are made and kept.
    ///   - clock: The clock renewals and tries again wait on.
    ///   - now: The device's time, which watches' ends are dated by.
    ///   - log: Where the alerts write what happens, under the "listings-nostr.alerts" category.
    ///   - pushPass: The app's push pass for a search's watch, sealed for its push relay, which the matcher pushes
    ///     the alerts with. Give the same pass for a search until it has to change, as a pass book that keeps its
    ///     passes does, such as NamusKitNotifications' `PushPassBook`: each new pass registers the watch again. An
    ///     error leaves a watch the matcher keeps as it is, and one due to be sent is tried again later.
    /// - Precondition: `storeKey` isn't empty.
    public init(
        registrar: AreaWatchRegistrar,
        indexing: ListingIndexing,
        store: any KeyValueStore,
        storeKey: String = "listings-nostr.saved-search-alerts",
        kind: Event.Kind = .classifiedListing,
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

    /// Brings the matcher's watches up to date with `searches`, the person's saved searches: registers each that
    /// alerts and the matcher can watch, and unregisters each it watches that's no longer among them, or whose alerts
    /// are off. Returns once the requests due are answered.
    ///
    /// Call it with every change of the saved searches, and once at launch. A search given twice counts once, as the
    /// first given. Once the data wipe's step has started withdrawing the watches, every call is left out, so nothing
    /// registers them again before the wipe stops the app's work; a wipe left pending is resumed at the next launch.
    public func sync(_ searches: [SavedSearch]) async {
        guard !isWithdrawn else {
            log.notice("Didn't sync: the watches are withdrawn for a data wipe")
            return
        }
        var wanted: [(id: SavedSearch.ID, watch: Watch)] = []
        var seen: Set<SavedSearch.ID> = []
        var readingEverywhere = 0
        for search in searches where seen.insert(search.id).inserted {
            if let watch = watch(of: search) {
                wanted.append((search.id, watch))
            } else if search.alerts != .off {
                readingEverywhere += 1
            }
        }
        if readingEverywhere > 0 {
            log.debug("Left out \(readingEverywhere) saved search(es) that read everywhere, which no matcher watches")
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
        guard !isWithdrawn else { return }
        readIfNeeded()
        let start = now()
        let wanted = wanted
        let wantedIDs = Set(wanted.map(\.id))
        var unregistered = 0
        for id in registrations.keys.sorted(by: { $0.rawValue < $1.rawValue })
        where !wantedIDs.contains(id) && isDue(id, at: start) && !isWithdrawn {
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
        for (id, watch) in wanted where isDue(id, at: start) && !isWithdrawn {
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
        guard !isWithdrawn else { return }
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
