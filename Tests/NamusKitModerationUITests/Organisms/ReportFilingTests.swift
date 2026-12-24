import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationUI
import NamusKitUI
import SwiftUI
import Testing

/// Filing from the kit's report sheet through the desk: the reasons the form offers for a kind of subject, and the
/// report the person's choice and words become, on its subject, dated by the app's clock.
///
/// The tests file through a ``ReportDesk`` over the in-memory operator, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct ReportFilingTests {
    @Test("The form offers the pinned reasons first, then the rest of the first list, then each group's, in order")
    func reasonsPinnedFirst() throws {
        let fixture = try FilingFixture()

        let forItem = fixture.filing.reasons(fixture.catalogue, for: .item)
        let forMessage = fixture.filing.reasons(fixture.catalogue, for: .message)

        #expect(forItem.map(\.id) == ["urgent", "spam", "fraud", "fake", "rude"])
        #expect(forMessage.map(\.id) == ["urgent", "spam", "fraud", "rude"])
        #expect(forItem.last == ReportForm.Reason(id: "rude", title: Text(verbatim: "Rude"), requiresDetails: true))
    }

    @Test("A report reaches the desk on its subject, for its reason, with the details, dated by the app's clock")
    func reportReachesTheDesk() async throws {
        let fixture = try FilingFixture()
        try await fixture.desk.start()
        let subject = try FilingSamples.message()

        let ticket = try await fixture.filing.file(subject, reasonID: "spam", details: "Asked for money first")

        #expect(ticket.subject == subject)
        #expect(ticket.state == .waiting)
        #expect(await fixture.desk.tickets().map(\.id) == [ticket.id])
        #expect(await eventually { await fixture.service.reports.count == 1 })
        let sent = try #require(await fixture.service.reports.first)
        #expect(sent.id == ticket.id)
        #expect(sent.subject == subject)
        #expect(sent.reasonID == (try FilingSamples.reasonID("spam")))
        #expect(sent.details == "Asked for money first")
        #expect(sent.creationDate == fixture.clock.date)
    }

    @Test("A reason the catalogue doesn't list for the subject's kind, or no reason, is refused, and nothing filed")
    func refusedReasonThrows() async throws {
        let fixture = try FilingFixture()
        try await fixture.desk.start()

        await #expect(throws: ModerationError.unknownReason) {
            try await fixture.filing.file(FilingSamples.message(), reasonID: "fake", details: "")
        }
        await #expect(throws: ModerationError.unknownReason) {
            try await fixture.filing.file(FilingSamples.item(), reasonID: "", details: "")
        }
        #expect(await fixture.desk.tickets().isEmpty)
    }

    @Test("Filing is the report sheet's closure as it is: the sheet's item is the subject reported")
    @MainActor
    func fitsTheReportSheet() async throws {
        let fixture = try FilingFixture()
        try await fixture.desk.start()
        let filing = fixture.filing
        let report: @MainActor (ReportSubject, String, String) async throws -> Void = { subject, reasonID, details in
            try await filing.file(subject, reasonID: reasonID, details: details)
        }
        _ = Color.clear.reportSheet(
            item: .constant(nil),
            question: Text(verbatim: "Why are you reporting this?"),
            reasons: filing.reasons(fixture.catalogue, for: .item),
            report: report
        )

        try await report(try FilingSamples.item(), "urgent", "")

        #expect(await fixture.desk.tickets().map(\.reasonID) == [try FilingSamples.reasonID("urgent")])
    }
}
