import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

/// The operator's report catalogue, read from the document its pinned keys sign on Nostr relays, in the person's
/// language, with the report key it announces.
///
/// The catalogue is the operator's application data (NIP-78, kind 30078) under an identifier, "report-catalogue" by
/// default, which NamusKitNostr's `OperatorDocumentSource` reads: only a copy one of the operator's keys signed
/// counts, the newest valid copy wins, and it's kept in the store for when no relay answers. A copy is read with
/// `ReportCatalogue(document:languages:requiring:limits:)`, strictly, in the person's languages, against the app's
/// required reasons and limits; one it refuses, such as a copy without a reason the app requires, never counts.
/// The copy is kept as it was signed, so a later launch in other languages picks its words again.
///
/// ```swift
/// let catalogue = CatalogueSource(
///     pool: pool, operators: [operatorKey], languages: Locale.preferredLanguages,
///     requiring: [childSafety], fallback: appCatalogue, store: files
/// )
/// let reasons = await catalogue.load()
/// ```
///
/// The kit ships no reasons: the app's own catalogue is the fallback, used when there's no valid copy from the relays
/// or kept. Each ``load()`` asks the relays; ``reportKey()`` gives the key the copy the last load read announces, and
/// asks only when no load has finished yet. A ``NostrReportService`` takes the catalogue and the key from one read as
/// it files a report, so the reasons a report is checked against and the key it goes to come from one signed copy,
/// whatever other loads do meanwhile. Its log, under "moderation-nostr.catalogue", holds counts and the fallbacks
/// taken, never a word of the catalogue, a key or the identifier. ``register(into:)`` adds the step that removes the
/// kept copy to the app's data wipe.
public actor CatalogueSource {
    /// What a valid copy holds: the catalogue, and the report key it announces.
    private struct Copy: Sendable {
        let catalogue: ReportCatalogue
        let reportKey: PublicKey?
    }

    private let source: OperatorDocumentSource<Copy>
    private let fallback: ReportCatalogue
    /// Where the newest valid copy is kept, and its path there.
    private let store: any FileStore
    private let path: String
    private let log: Log
    /// The copy the last load read; nil when it read none, or none has finished.
    private var lastCopy: Copy?
    /// Whether a load has finished since the source was made or wiped.
    private var hasRead = false
    /// Counts the data wipes, so a load that ends after one isn't remembered.
    private var wipes = 0

    /// Creates a source of the operator's catalogue.
    ///
    /// - Parameters:
    ///   - pool: The relays to ask.
    ///   - operators: The keys that may sign the catalogue, pinned by the app.
    ///   - identifier: The catalogue's `d` tag; "report-catalogue" by default.
    ///   - languages: The person's languages, the one they prefer first, such as `Locale.preferredLanguages`.
    ///   - required: The reasons the app insists on: a copy without one of them doesn't count. None by default.
    ///   - limits: How much a catalogue may hold; the Moderation kit's defaults unless the app sets its own.
    ///   - fallback: The app's own catalogue, for when there's no valid copy.
    ///   - store: Where the newest valid copy is kept.
    ///   - directory: The directory in `store` the copy is kept in, under the identifier's name; "operator-feed" by
    ///     default, beside the operator feed's file.
    ///   - timeLimit: How long a load waits for the relays before it goes on with the copies that came, and the kept
    ///     one; 10 seconds by default.
    ///   - clock: The clock the time limit is timed on.
    ///   - now: The date, which a copy's date is compared with.
    ///   - log: Where the source logs, under "moderation-nostr.catalogue".
    public init(
        pool: RelayPool,
        operators: Set<PublicKey>,
        identifier: String = "report-catalogue",
        languages: [String],
        requiring required: Set<ReportCatalogue.Reason.ID> = [],
        limits: ReportCatalogue.Limits = ReportCatalogue.Limits(),
        fallback: ReportCatalogue,
        store: some FileStore,
        directory: String = "operator-feed",
        timeLimit: Duration = .seconds(10),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "moderation-nostr.catalogue"
        let copyLog = log
        let path = "\(directory)/\(identifier).json"
        source = OperatorDocumentSource(
            identifier: identifier,
            operators: operators,
            pool: pool,
            store: store,
            path: path,
            timeLimit: timeLimit,
            clock: clock,
            now: now,
            log: log
        ) { event in
            Copy(
                catalogue: try ReportCatalogue(
                    document: Data(event.content.utf8), languages: languages, requiring: required, limits: limits
                ),
                reportKey: Self.reportKey(in: event, log: copyLog)
            )
        }
        self.fallback = fallback
        self.store = store
        self.path = path
        self.log = log
    }

    /// The catalogue of the newest valid copy, from the relays or kept from before; the app's fallback when there's
    /// none. Each load asks the relays.
    public func load() async -> ReportCatalogue {
        await loadWithReportKey().catalogue
    }

    /// Loads as ``load()`` does, and gives with the catalogue the report key the same copy announces: nil when it
    /// announces none, or there's no valid copy and the catalogue is the app's.
    func loadWithReportKey() async -> (catalogue: ReportCatalogue, reportKey: PublicKey?) {
        guard let copy = await read() else {
            log.notice("No valid catalogue from the relays or kept: using the app's own")
            return (fallback, nil)
        }
        log.debug("Read the operator's catalogue: \(copy.catalogue.reasons.count) reasons")
        return (copy.catalogue, copy.reportKey)
    }

    /// The key reports go to, as the copy the last ``load()`` read announces it in a `["report-key", hex]` tag; nil
    /// when it announces none, or that load found no valid copy, so the report service keeps the key the app pinned.
    /// Before any load has finished, it loads.
    ///
    /// A tag that holds no key, such as one in uppercase hex or a point off the curve, is ignored.
    public func reportKey() async -> PublicKey? {
        let copy = if hasRead { lastCopy } else { await read() }
        guard let copy else {
            log.notice("No valid catalogue from the relays or kept: no report key announced")
            return nil
        }
        return copy.reportKey
    }

    /// Adds the source's step to a data wipe, under the ID "moderation-nostr.catalogue": it forgets the copy the last
    /// load read, and removes the kept copy, in whichever directory it's kept. An ``OperatorFeed``'s step removes it as
    /// well when it's kept in the feed's directory, as it is by default; either step may run first.
    ///
    /// When the store can't remove the copy, as before the device's first unlock, the step throws, so the wipe stays
    /// pending and runs it again; the copy the last load read is forgotten either way.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("moderation-nostr.catalogue") { try await self.removeAll() })
    }

    /// The newest valid copy, from the relays or kept from before, remembered for ``reportKey()`` unless a data wipe
    /// came while it was read.
    private func read() async -> Copy? {
        let wiped = wipes
        let copy = await source.load()
        if wipes == wiped {
            lastCopy = copy
            hasRead = true
        }
        return copy
    }

    /// Forgets the copy the last load read, and removes the kept copy.
    private func removeAll() throws {
        wipes += 1
        lastCopy = nil
        hasRead = false
        do {
            try store.remove(path)
        } catch {
            log.error("Couldn't remove the kept catalogue, for a data wipe: \(error)")
            throw error
        }
        log.info("Removed the kept catalogue, for a data wipe")
    }

    /// The key the first `report-key` tag of `event` holds; nil when it has none, or the tag holds no key.
    private static func reportKey(in event: Event, log: Log) -> PublicKey? {
        guard let tag = event.tags(named: "report-key").first else { return nil }
        guard let value = tag.value, let key = try? PublicKey(hexEncoded: value) else {
            log.warning("Ignored the catalogue's report key: its tag holds no key")
            return nil
        }
        return key
    }
}
