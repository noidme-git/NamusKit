import Foundation
import NamusKitCore
import NamusKitPlaces
import Observation

/// The model behind live-location sharing: the share sheet's choices, the shares on, one for each recipient, and the
/// actions on them: start sharing, extend, stop sharing, and who has viewed each.
///
/// - **The sheet.** Choose a duration from ``durations``, a ``selectedPrecision``, and the recipients, people or chats
///   by the app's identifiers, up to the ``recipientPolicy``'s limit. ``startSharing()`` starts a share with each.
/// - **The shares.** Each recipient gets a NamusKitPlaces `LocationShare` of their own, which follows the location,
///   paces its updates and ends by itself, and hands its updates to the app's ``LiveShareSender``. ``shares``
///   lists them as ``LiveShare`` values, newest first, with each ended one kept as long as the ``stopPolicy`` says, so
///   the screen can say why it ended.
/// - **Extending.** ``extendSharing(_:by:)`` gives a share more time without the recipient seeing it end: the share
///   carries on under the same identifier, its updates numbered on, with the later end date.
/// - **Stopping.** ``stopSharing(_:)`` or ``stopSharingAll()``; a share also ends when its time runs out, when the
///   person takes the permission away, when the system stops giving locations, and, if the stop policy says so, when
///   Low Power Mode comes on (``setLowPowerMode(_:)``), which also refuses new shares while it's on.
/// - **Viewers.** Tell the model who viewed a share as the app learns it, with ``noteViewed(by:in:at:)``.
/// - **Relaunches.** The model keeps the shares on in the app's key-value store, and ``restore()`` carries them on
///   after a relaunch: a share whose time ran out meanwhile sends only its end, and one that can't carry on, as when
///   the person took the permission away while the app was closed, tells its recipient it ended, and why.
///
/// Make one model for the app, where it starts, not one for each screen: the shares run until they end, whichever
/// screen is showing. It has no screen lifecycle of its own to start and stop; ``restore()`` is its launch step.
///
/// ```swift
/// let sharing = LiveLocationModel(
///     source: SystemLocationSource(log: log),
///     sender: ChatSender(messenger: messenger),
///     store: settings,
///     log: log
/// )
/// await sharing.restore()
///
/// sharing.toggleRecipient(chat.id)
/// sharing.selectDuration(.seconds(60 * 60))
/// try await sharing.startSharing()
/// ```
///
/// The model logs under "places-ui.sharing": the sheet's choices, starts, extensions, stops and ends with their
/// reasons, updates handed over, views, and saving, with shares, recipients and viewers only redacted; never a
/// location. The shares themselves log under NamusKitPlaces' "places.sharing".
@MainActor
@Observable
public final class LiveLocationModel {
    // MARK: The sheet

    /// The duration the next start shares for: one of ``durations``' choices.
    public internal(set) var selectedDuration: Duration

    /// How precise the locations of the next start are.
    public internal(set) var selectedPrecision: LocationPrecision

    /// Who the next start shares with: people or chats, by the app's identifiers.
    public internal(set) var selectedRecipients: Set<String> = []

    /// Whether ``startSharing()`` would start: someone is chosen, within the recipient policy's limit, and Low Power
    /// Mode doesn't stop shares.
    public var canStart: Bool {
        refusalToStart(with: selectedRecipients) == nil
    }

    // MARK: The shares

    /// The shares, newest first: those on, and those ended for less than the stop policy's lifetime.
    public internal(set) var shares: [LiveShare] = []

    /// Why the last sharing action failed or was refused; nil until one is, and once one succeeds.
    public internal(set) var sharingError: PlacesUIError?

    /// Whether Low Power Mode is on, as the app last said.
    public internal(set) var isLowPowerModeOn = false

    /// The shares on: starting or sharing.
    public var activeShares: [LiveShare] {
        shares.filter(\.isActive)
    }

    /// Whether any share is on.
    public var isSharing: Bool {
        shares.contains(where: \.isActive)
    }

    /// The share on with `recipient`, if there's one.
    public func activeShare(with recipient: String) -> LiveShare? {
        shares.first { $0.recipient == recipient && $0.isActive }
    }

    // MARK: Policies

    /// The durations the sheet offers, and the longest a share may run.
    public let durations: SharingDurations
    /// How many recipients the person may share with at once.
    public let recipientPolicy: SharingRecipientPolicy
    /// What else stops a share, and how long an ended one stays listed.
    public let stopPolicy: SharingStopPolicy

    // MARK: Dependencies

    let sender: any LiveShareSender
    let journal: ShareJournal
    let makeShare: @Sendable (_ relay: ShareRelay, _ spec: SavedShare) -> LocationShare
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let log: Log

    // MARK: Work under way

    enum TaskKey: Hashable, Sendable {
        /// Following the state of a share.
        case follow(UUID)
        /// Taking an ended share off the list.
        case removal(UUID)
    }

    @ObservationIgnored let tasks = OwnedTasks<TaskKey>()
    /// The shares on, by identifier.
    @ObservationIgnored var runs: [UUID: ShareRun] = [:]
    @ObservationIgnored var hasRestored = false

    /// The recipients of the shares on, from the list the screen observes, which holds a share for each run.
    var activeRecipients: Set<String> {
        Set(shares.lazy.filter(\.isActive).map(\.recipient))
    }

    /// Why starting shares with `chosen` isn't allowed now; nil when it is.
    func refusalToStart(with chosen: Set<String>) -> PlacesUIError? {
        if stopPolicy.stopsInLowPowerMode, isLowPowerModeOn {
            return .lowPowerMode
        }
        return recipientPolicy.refusal(forSharingWith: chosen, whileSharingWith: activeRecipients)
    }

    /// Creates a model. It starts nothing until ``startSharing()`` or ``restore()``.
    ///
    /// - Parameters:
    ///   - source: Where locations come from: NamusKitPlaces' `SystemLocationSource` in the app, one that follows the
    ///     location in the background if shares should go on while the app is.
    ///   - sender: The app's way of sending each update to its recipient.
    ///   - durations: The durations the sheet offers; ``SharingDurations/standard`` by default.
    ///   - precision: How precise shared locations are, until the person chooses; a district's by default, the
    ///     coarsest.
    ///   - recipientPolicy: How many recipients at once; ``SharingRecipientPolicy/standard`` by default.
    ///   - stopPolicy: What else stops a share; ``SharingStopPolicy/standard`` by default.
    ///   - sharePolicy: How each share paces its updates; NamusKitPlaces' standard by default.
    ///   - store: Where the shares on are kept, to carry them on after a relaunch; in memory by default, which keeps
    ///     nothing past the app's life. It holds each share's recipient identifier, end date and precision, never a
    ///     location: pass a store kept on the device and wiped with the app's data, not one synced elsewhere.
    ///   - storeKey: The key they're kept under.
    ///   - clock: The clock the shares' timers and the list's run on. Tests pass one they move by hand.
    ///   - now: The date, for end dates and how old a location is. Tests pass their clock's date.
    ///   - log: Where the model writes what it does, under "places-ui.sharing"; nothing by default.
    public init(
        source: any LocationSource,
        sender: any LiveShareSender,
        durations: SharingDurations = .standard,
        precision: LocationPrecision = .district,
        recipientPolicy: SharingRecipientPolicy = .standard,
        stopPolicy: SharingStopPolicy = .standard,
        sharePolicy: LocationShare.Policy = .standard,
        store: any KeyValueStore = InMemoryKeyValueStore(),
        storeKey: String = "places-ui.live-shares",
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "places-ui.sharing"
        self.sender = sender
        self.durations = durations
        self.recipientPolicy = recipientPolicy
        self.stopPolicy = stopPolicy
        self.now = now
        self.log = log
        selectedDuration = durations.defaultChoice
        selectedPrecision = precision
        stopwatch = Stopwatch(clock)
        journal = ShareJournal(store: store, key: storeKey, log: log)
        makeShare = { [log] relay, spec in
            LocationShare(
                until: spec.endDate,
                startingAt: spec.nextSequence,
                precision: spec.precision,
                policy: sharePolicy,
                source: source,
                sender: relay,
                clock: clock,
                now: now,
                log: log
            )
        }
    }

    // MARK: The sheet's choices

    /// Chooses how long the next start shares for. A duration the sheet doesn't offer is refused, and logged.
    public func selectDuration(_ duration: Duration) {
        guard durations.offers(duration) else {
            sharingError = .durationNotOffered
            log.warning("Didn't choose a duration the sheet doesn't offer: \(PlacesUIError.durationNotOffered)")
            return
        }
        guard duration != selectedDuration else { return }
        selectedDuration = duration
        log.debug("Chose to share for \(duration)")
    }

    /// Chooses how precise the locations of the next start are.
    public func selectPrecision(_ precision: LocationPrecision) {
        guard precision != selectedPrecision else { return }
        selectedPrecision = precision
        log.notice("Chose \(public: precision.rawValue) precision for the next share")
    }

    /// Chooses `recipient` for the next start, or takes them off if they're chosen. A recipient past the policy's
    /// limit, counting the shares on, is refused, and logged.
    public func toggleRecipient(_ recipient: String) {
        if selectedRecipients.contains(recipient) {
            selectedRecipients.remove(recipient)
            log.debug("Took \(redacted: recipient) off the recipients")
            return
        }
        let chosen = selectedRecipients.union([recipient])
        if let refusal = recipientPolicy.refusal(forSharingWith: chosen, whileSharingWith: activeRecipients) {
            sharingError = refusal
            log.warning("Didn't choose \(redacted: recipient): \(refusal)")
            return
        }
        selectedRecipients = chosen
        log.debug("Chose \(redacted: recipient) to share with")
    }

    /// Takes every recipient off, as when the sheet is dismissed.
    public func clearRecipients() {
        guard !selectedRecipients.isEmpty else { return }
        log.debug("Took \(selectedRecipients.count) recipients off")
        selectedRecipients = []
    }
}
