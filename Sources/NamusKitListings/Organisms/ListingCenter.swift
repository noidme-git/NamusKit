import Foundation
import NamusKitCore
import NamusKitSync

/// Where an app's listings live on the device: the marketplace's catalogue and the person's listings, drafts,
/// offers, saved searches, saved listings and allowances, kept across launches, with every change sent to the backend
/// once, in order, and tried again until it's done.
///
/// Make one when the person signs in, start it, and keep it while they're signed in:
///
/// ```swift
/// let listings = ListingCenter(
///     service: MarketplaceService(client: client),
///     account: person,
///     store: DiskFileStore(
///         directory: .applicationSupportDirectory.appending(path: "Listings"),
///         protection: .completeUntilFirstUserAuthentication,
///         isExcludedFromBackup: true
///     ),
///     log: log
/// )
/// try await listings.start()
/// _ = await listings.refresh()
///
/// let draft = await listings.makeDraft(in: bicycles)
/// _ = try await listings.addPhoto(jpeg, contentType: "image/jpeg", to: draft.id)
/// let write = try await listings.submit(draft.id)
/// if case .failed(let error) = await listings.outcome(of: write) { show(error) }
/// ```
///
/// It holds to these rules, whichever ``ListingService`` it's given:
///
/// - **What the backend confirmed.** ``snapshot`` holds what the backend answered and refreshed, with the moves time
///   makes applied as their dates pass, on the clock it's given: a listing expires, an offer lapses, a placement ends
///   and with it the listing's sponsored mark, an allowance runs out. It never shows a change before the backend
///   applies it; ``ListingsSnapshot/writes`` say what's on its way.
/// - **Checked, then sent once.** Every change is checked against what the person will see once the changes on their
///   way land, and throws at once with what's wrong, sending nothing. One that passes goes through an outbox, kept
///   across relaunches, with a key the backend applies once, so a change sent again after a lost answer happens
///   once. The changes to one thing go one at a time, in the order they were made. A backend that can't be reached
///   is tried again after a backoff, or at once on ``retry()``; one that refuses a change fails it, and a refused
///   draft keeps the reason.
/// - **Photos.** A photo added to a draft, up to the policy's ``Policy/maximumPhotoByteCount``, starts uploading at
///   once, through the outbox under a key of its own, and the draft records the uploaded copy, so a relaunch uploads
///   only what's left. A submit waits on the device for the uploads still running. A photo removed from a draft, and
///   a discarded draft's, has its uploaded copy deleted. Its bytes stay on the device while a draft or a change on its
///   way shows it.
/// - **Saved listings and searches.** Saving a listing or unsaving it shows at once, up to the policy's
///   ``Policy/maximumSavedListings``, and goes back if the backend refuses it; a saved listing that has gone stays,
///   shown as unavailable, until it's unsaved. A backend that keeps no saved listings or searches, answering
///   ``ListingsError/unsupported``, leaves them to the device, which keeps them alone.
/// - **Offers.** Listings owns an offer's state: each step goes through the policy's ``Policy/negotiation``, whether
///   the person takes it or it reaches them from a conversation, through ``receive(_:from:at:)``.
/// - **What a draft is offered.** ``options(for:in:given:)`` gives an attribute's options for the values chosen, those
///   the backend loads kept in memory for a while. ``allowanceChoice(for:in:regionCode:)`` says which allowance a
///   listing would use, in the policy's ``Policy/allowanceOrder``, with the listings on their way taken off, and
///   ``redeem(_:)`` keeps what a package bought at once.
/// - **Files.** What it keeps lives under its directory of the store, as <doc:DataFormats> gives it. A file in a
///   version newer than this kit reads is left as it is, and one it can't read is removed. ``start()`` throws the
///   store's error, as before the first unlock, and starts nothing.
/// - **Data wipe.** ``register(into:)`` adds the step that erases everything it holds, ``removeAll()``: the changes on
///   their way are never sent, and nothing that comes back from before the wipe is kept.
/// - **Changes as they happen.** ``snapshots()`` streams the snapshot now and each change after it, never the same
///   snapshot twice in a row. A new one comes, too, at each moment time changes what a screen shows, though nothing
///   the snapshot holds changes, as when an offer dated ahead of the device's clock may first be answered.
///
/// Start never calls the backend: call ``refresh(_:)`` when the person signs in, when the app comes to the
/// foreground, and on a push.
public actor ListingCenter {
    /// The marketplace's rules the centre applies, and the limits of what it keeps.
    public struct Policy: Sendable, Hashable {
        /// The moves a listing may make.
        public var lifecycle: ListingLifecycle
        /// The rules for offers.
        public var negotiation: ListingOffer.Negotiation
        /// The order allowances are taken in, for ``ListingCenter/allowanceChoice(for:in:regionCode:)``.
        public var allowanceOrder: AllowanceLedger.Order
        /// How long a change may wait to be done before it fails as ``ListingsError/expired``. Keep it no longer
        /// than the backend keeps a change's key.
        public var writeLifetime: Duration
        /// The most searches the person may save; nil for no limit.
        public var savedSearchLimit: Int?
        /// The most listings kept: the person's own, read page by page, and the other people's listings they looked
        /// at.
        public var cachedListingLimit: Int
        /// The largest photo a draft takes, in bytes.
        public var maximumPhotoByteCount: Int
        /// The most listings the person may save.
        public var maximumSavedListings: Int
        /// When a saved search's alerts are due, for ``ListingCenter/checkSavedSearches()``.
        public var alertSchedule: SavedSearchSchedule

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - lifecycle: The moves a listing may make; the standard lifecycle by default.
        ///   - negotiation: The rules for offers; the standard rules by default.
        ///   - allowanceOrder: The order allowances are taken in; the one that ends first by default.
        ///   - writeLifetime: How long a change may wait to be done; 7 days by default.
        ///   - savedSearchLimit: The most searches the person may save; nil, the default, for no limit.
        ///   - cachedListingLimit: The most listings kept; 500 by default.
        ///   - maximumPhotoByteCount: The largest photo a draft takes, in bytes; 10 MiB by default.
        ///   - maximumSavedListings: The most listings the person may save; 500 by default.
        ///   - alertSchedule: When a saved search's alerts are due; as they come with a 15-minute quiet period, once
        ///     a day or once a week, as the search asks, by default.
        public init(
            lifecycle: ListingLifecycle = .standard,
            negotiation: ListingOffer.Negotiation = .standard,
            allowanceOrder: AllowanceLedger.Order = .endingSoonest,
            writeLifetime: Duration = .seconds(7 * 86_400),
            savedSearchLimit: Int? = nil,
            cachedListingLimit: Int = 500,
            maximumPhotoByteCount: Int = 10 * 1_048_576,
            maximumSavedListings: Int = 500,
            alertSchedule: SavedSearchSchedule = .standard
        ) {
            self.lifecycle = lifecycle
            self.negotiation = negotiation
            self.allowanceOrder = allowanceOrder
            self.writeLifetime = writeLifetime
            self.savedSearchLimit = savedSearchLimit
            self.cachedListingLimit = cachedListingLimit
            self.maximumPhotoByteCount = maximumPhotoByteCount
            self.maximumSavedListings = maximumSavedListings
            self.alertSchedule = alertSchedule
        }

        /// The standard lifecycle and negotiation, the allowance that ends first, a week for a change, no limit on
        /// saved searches, 500 listings kept, photos up to 10 MiB, 500 saved listings, and the standard schedule of
        /// saved-search alerts.
        public static let standard = Policy()
    }

    /// The work the centre runs on its own.
    enum Work: Hashable, Sendable {
        /// Applying what the backend answers.
        case answers
        /// Following the outbox's updates.
        case outboxUpdates
        /// Waiting for the next moment time changes the snapshot.
        case expiry
        /// Reading the allowances again: once one renews, or a listing posted or renewed has used one.
        case allowances
    }

    let service: any ListingService
    let account: PersonID
    let files: ListingFiles
    /// The marketplace's rules the centre applies and the limits of what it keeps, as it was made with them: what a
    /// part that decides beside the centre reads, such as which answers an offer's card offers, so both follow the
    /// same rules.
    public nonisolated let policy: Policy
    let locale: Locale
    let timeZone: TimeZone
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let log: Log
    let outbox: Outbox
    let transport: ServiceTransport
    let events: AsyncStream<ServiceTransport.Event>
    let broadcast = StateBroadcast(ListingsSnapshot.empty)
    let tasks = OwnedTasks<Work>()

    /// What the centre holds now; ``publish()`` hands it to readers.
    var current = ListingsSnapshot.empty
    var isStarted = false
    /// Whether the files have been read, once, by a start, or are no longer to be read, after a data wipe.
    var isLoaded = false
    /// The files left as they are because they're in a newer version, which the centre doesn't write over.
    var heldBack = HeldBack()
    /// The writes applied lately, the latest last, for ``outcome(of:)``.
    var appliedWrites: [ListingWrite.ID] = []
    /// The listings saved as the backend confirmed them, or as the device keeps them when the backend keeps none, the
    /// latest saved first; the snapshot shows them with the saves and unsaves on their way applied.
    var confirmedSavedListings: [SavedListing] = []
    /// What each saved search alerted, so that no listing alerts twice.
    var alertRecords: [SavedSearch.ID: AlertRecord] = [:]
    /// The changes on their way kept back from the outbox while they wait for photos to upload.
    var keptBack: Set<ListingWrite.ID> = []
    /// How many times what the centre holds was erased, so a read begun before ``removeAll()`` keeps nothing after it.
    var wipeCount = 0
    /// How many times each part of the snapshot changed in this run, by an answer, a step, time or a refresh, so a
    /// refresh that read a part before a change landed doesn't write over the change.
    var partChanges: [ListingsSnapshot.Part: Int] = [:]
    /// The options of attributes loaded from the backend lately, until the catalogue is refreshed.
    var loadedOptions = LoadedOptions()

    /// Creates a centre. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - service: The marketplace's backend.
    ///   - account: The person signed in, whom every call is made as.
    ///   - store: Where the centre keeps what it holds, which is the person's data: protect its files (on iOS, at
    ///     least until the first unlock) and keep them out of backups.
    ///   - directory: The directory of `store` the centre keeps its files in; one of its own.
    ///   - locale: The person's locale, which decides whether two saved searches are the same.
    ///   - timeZone: The person's time zone, which decides the day a draft's dates are checked against.
    ///   - policy: The marketplace's rules and the limits of what the centre keeps.
    ///   - clock: The clock that waits for time to change the snapshot, and times the outbox's backoffs.
    ///   - now: The date now, which dates changes and decides what time has changed.
    ///   - log: Where to write what happens, under "listings", and each send under "listings.writes". Identifiers are
    ///     redacted, and nothing a person wrote is written.
    public init(
        service: any ListingService,
        account: PersonID,
        store: some FileStore,
        directory: String = "listings",
        locale: Locale = .current,
        timeZone: TimeZone = .current,
        policy: Policy = .standard,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "listings"
        let files = ListingFiles(store: store, directory: directory)
        let (transport, events) = ServiceTransport.make(service: service, files: files, log: log)
        self.service = service
        self.account = account
        self.files = files
        self.policy = policy
        self.locale = locale
        self.timeZone = timeZone
        stopwatch = Stopwatch(clock)
        self.now = now
        self.log = log
        self.transport = transport
        self.events = events
        outbox = Outbox(
            transports: [transport],
            store: store,
            directory: "\(directory)/outbox",
            policy: Outbox.Policy(maximumAttempts: 1, lifetime: policy.writeLifetime),
            clock: clock,
            now: now,
            log: log
        )
    }

    // MARK: Running

    /// Reads what the centre kept, sends the changes still on their way, and starts applying the moves time makes.
    ///
    /// Call it once the app can read its files. Calling it while started does nothing; after ``stop()``, it starts
    /// sending again.
    ///
    /// - Throws: The store's error when the files can't be read, such as `CoreError.deviceLocked` before the first
    ///   unlock. Nothing starts; call it again later.
    public func start() async throws {
        guard !isStarted else {
            log.debug("Asked to start while started: nothing to do")
            return
        }
        do {
            try await outbox.start()
        } catch {
            log.error("Couldn't start: the files can't be read now: \(error)")
            throw error
        }
        // Read only now, with no wait before taking what's read: a call made while the outbox started kept its
        // files, so they're read too, and nothing it did is written over. Another start, or a data wipe, may have
        // come first: what they did stands.
        let kept: Kept?
        do {
            kept = isLoaded ? nil : try loadKept()
        } catch {
            log.error("Couldn't start: the files can't be read now: \(error)")
            if !isStarted {
                await outbox.stop()
            }
            throw error
        }
        if let kept {
            isLoaded = true
            current = kept.snapshot
            confirmedSavedListings = kept.savedListings
            alertRecords = kept.alertRecords
            heldBack = kept.heldBack
        }
        followAnswers()
        await followOutbox()
        if kept != nil {
            await sendAgain(current.writes)
        }
        guard !isStarted else { return }
        isStarted = true
        publish()
        removeUnusedPhotos()
        log.info("Started with \(current.drafts.count) drafts and \(current.writes.count) changes")
    }

    /// Stops sending changes and applying the moves time makes, until ``start()``. A change being sent finishes, and
    /// its answer is applied.
    public func stop() async {
        guard isStarted else {
            log.debug("Asked to stop while stopped: nothing to do")
            return
        }
        isStarted = false
        tasks.cancel(.expiry)
        await outbox.stop()
        log.info("Stopped")
    }

    // MARK: The snapshot

    /// What the centre holds now.
    public var snapshot: ListingsSnapshot {
        current
    }

    /// A stream of the snapshot now and each change after it, until the reader stops. While the centre is started, a
    /// new snapshot also comes at each moment ``ListingsSnapshot/nextChange(after:lifecycle:negotiation:)`` gives, so
    /// a screen works out again what depends on time, such as an offer's answers or a listing's sponsored mark.
    public nonisolated func snapshots() -> AsyncStream<ListingsSnapshot> {
        broadcast.makeStream()
    }

    /// Hands the snapshot to its readers, as time leaves it now while started, so an answer or a step dated before a
    /// move time makes shows that move, and with the saved listings as the saves on their way leave them; then waits
    /// for the next moment time changes it.
    func publish() {
        if isStarted {
            current = current.advanced(to: now(), lifecycle: policy.lifecycle)
        }
        current.savedListings = shownSavedListings()
        broadcast.publish(current)
        watchTime()
    }

    /// The day it is for the person, as a year, a month and a day in the Gregorian calendar.
    func today() -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.dateComponents([.year, .month, .day], from: now())
    }

    /// The listing with the identifier `id`: the one the centre holds, or the backend's.
    func known(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        if let listing = current.listing(id) {
            return listing
        }
        return try await listing(id)
    }
}
