import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import NamusKitModeration
import NamusKitModerationUI
import NamusKitUI
import SwiftUI
import Testing

/// Reporting a listing from its menu, through the app's report desk: the report sheet offers the reasons the desk's
/// catalogue lists for items, the kit's six when the app passes the kit's catalogue as its fallback, and the report
/// reaches the desk on the listing as an item, owned by its owner, for the reason and with the words the person gave.
///
/// The tests file through a `ReportDesk` over the in-memory operator, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct ListingReportingTests {
    /// The kit's catalogue, in English, as an app without one of its own gives its desk.
    static let catalogue = ListingWords.reportCatalogue(locale: Locale(identifier: "en_US"))

    let clock: ManualClock
    let service: InMemoryReportService
    let desk: ReportDesk
    let filing: ReportFiling

    /// Filing over a desk over the in-memory operator, both listing the kit's reasons, its files in memory, on a clock
    /// the test holds; the desk isn't started.
    init() {
        let (clock, catalogue) = (ManualClock(), Self.catalogue)
        self.clock = clock
        service = InMemoryReportService(catalogue: catalogue, now: { clock.date })
        desk = ReportDesk(
            service: service, catalogueSource: { catalogue }, store: InMemoryFileStore(), clock: clock,
            now: { clock.date }
        )
        filing = ReportFiling(desk: desk, now: { clock.date })
    }

    @Test("The sheet offers the catalogue's reasons for items, in order; something else asks for the person's words")
    func sheetOffersTheCataloguesItemReasons() {
        let reasons = filing.reasons(Self.catalogue, for: .item)

        #expect(reasons == [
            ReportForm.Reason(id: "scam", title: Text(verbatim: "Scam or fraud")),
            ReportForm.Reason(id: "prohibited", title: Text(verbatim: "Not allowed on the marketplace")),
            ReportForm.Reason(id: "offensive", title: Text(verbatim: "Offensive or inappropriate")),
            ReportForm.Reason(id: "wrong-category", title: Text(verbatim: "Wrong category")),
            ReportForm.Reason(id: "unavailable", title: Text(verbatim: "No longer available")),
            ReportForm.Reason(id: "other", title: Text(verbatim: "Something else"), requiresDetails: true)
        ])
        #expect(filing.reasons(Self.catalogue, for: .person).isEmpty)
    }

    @Test("A report on a listing reaches the desk on it as an item, owned by its owner, with the person's words")
    func reportReachesTheDeskAsAnItem() async throws {
        try await desk.start()
        let listing = Samples.bicycle()

        let ticket = try await filing.file(listing.reportSubject, reasonID: "other", details: "Asks to pay outside")

        #expect(ticket.subject == listing.reportSubject)
        #expect(await eventually { await service.reports.count == 1 })
        let sent = try #require(await service.reports.first)
        #expect(sent.subject == .item(try #require(ContentID(rawValue: "bike-1")), owner: Samples.seller))
        #expect(sent.subject.kind == .item)
        #expect(sent.reasonID.rawValue == "other")
        #expect(sent.details == "Asks to pay outside")
        #expect(sent.creationDate == clock.date)
    }

    @Test("A report for something else without the person's words is refused, and nothing is filed")
    func somethingElseNeedsWords() async throws {
        try await desk.start()

        await #expect(throws: ModerationError.invalidReport) {
            try await filing.file(Samples.bicycle().reportSubject, reasonID: "other", details: "  ")
        }
        #expect(await desk.tickets().isEmpty)
    }
}
