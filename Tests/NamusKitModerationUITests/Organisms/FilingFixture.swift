import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationUI
import Testing

/// What the filing suites report with: an operator's catalogue and subjects, all neutral of any app.
enum FilingSamples {
    /// The reasons the sample operator lists, in its order: "spam" in the first list; "fraud" under Scams; "rude"
    /// under Behaviour, which needs details; "fake" under Scams, for items only; and the pinned "urgent" last.
    static func catalogue() throws -> ReportCatalogue {
        ReportCatalogue(
            version: 1,
            issuedDate: Date(timeIntervalSince1970: 1_700_000_000),
            reasons: [
                ReportCatalogue.Reason(id: try reasonID("spam"), title: "Spam"),
                ReportCatalogue.Reason(id: try reasonID("fraud"), title: "Fraud", group: "Scams"),
                ReportCatalogue.Reason(
                    id: try reasonID("rude"), title: "Rude", requiresDetails: true, group: "Behaviour"
                ),
                ReportCatalogue.Reason(id: try reasonID("fake"), title: "Fake", subjects: [.item], group: "Scams"),
                ReportCatalogue.Reason(id: try reasonID("urgent"), title: "Urgent", isPinned: true)
            ]
        )
    }

    static func reasonID(_ text: String) throws -> ReportCatalogue.Reason.ID {
        try #require(ReportCatalogue.Reason.ID(rawValue: text))
    }

    /// An item, such as a listing, and who posted it.
    static func item() throws -> ReportSubject {
        .item(try #require(ContentID(rawValue: "item-1")), owner: PersonID(rawValue: "owner-1"))
    }

    /// A message in a conversation, and who wrote it.
    static func message() throws -> ReportSubject {
        .message(
            try #require(ContentID(rawValue: "message-1")),
            in: try #require(ContentID(rawValue: "conversation-1")),
            author: try #require(PersonID(rawValue: "author-1"))
        )
    }
}

/// Filing over a desk over the in-memory operator, its files in memory, on a clock the test holds.
struct FilingFixture {
    let clock: ManualClock
    let catalogue: ReportCatalogue
    let service: InMemoryReportService
    let desk: ReportDesk
    let filing: ReportFiling

    /// Creates filing over a desk, not started; filing writes to `log`, the desk to none.
    init(log: Log = .disabled) throws {
        let catalogue = try FilingSamples.catalogue()
        let clock = ManualClock()
        self.clock = clock
        self.catalogue = catalogue
        service = InMemoryReportService(catalogue: catalogue, now: { clock.date })
        desk = ReportDesk(
            service: service,
            catalogueSource: { catalogue },
            store: InMemoryFileStore(),
            clock: clock,
            now: { clock.date }
        )
        filing = ReportFiling(desk: desk, now: { clock.date }, log: log)
    }
}
