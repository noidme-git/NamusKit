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
/// or kept. Its log, under "moderation-nostr.catalogue", holds counts and the fallbacks taken, never a word of the
/// catalogue, a key or the identifier.
public struct CatalogueSource: Sendable {
    /// What a valid copy holds: the catalogue, and the report key it announces.
    private struct Copy: Sendable {
        let catalogue: ReportCatalogue
        let reportKey: PublicKey?
    }

    private let source: OperatorDocumentSource<Copy>
    private let fallback: ReportCatalogue
    private let log: Log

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
        source = OperatorDocumentSource(
            identifier: identifier,
            operators: operators,
            pool: pool,
            store: store,
            path: "\(directory)/\(identifier).json",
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
        self.log = log
    }

    /// The catalogue of the newest valid copy, from the relays or kept from before; the app's fallback when there's
    /// none.
    public func load() async -> ReportCatalogue {
        guard let copy = await source.load() else {
            log.notice("No valid catalogue from the relays or kept: using the app's own")
            return fallback
        }
        log.debug("Read the operator's catalogue: \(copy.catalogue.reasons.count) reasons")
        return copy.catalogue
    }

    /// The key reports go to, as the newest valid copy announces it in a `["report-key", hex]` tag; nil when it
    /// announces none, or there's no valid copy, so the report service keeps the key the app pinned.
    ///
    /// A tag that holds no key, such as one in uppercase hex or a point off the curve, is ignored.
    public func reportKey() async -> PublicKey? {
        guard let copy = await source.load() else {
            log.notice("No valid catalogue from the relays or kept: no report key announced")
            return nil
        }
        return copy.reportKey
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
