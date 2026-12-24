import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// What the desk's suites file reports with: a catalogue, subjects and reports, all neutral of any app.
enum DeskSamples {
    /// The reasons the sample operator lists: "spam" for anything, "fake" for items only, and the pinned "urgent" on
    /// a clock that promises an acknowledgement within two hours and a decision within a day.
    static func catalogue() throws -> ReportCatalogue {
        let fast = try #require(ResponseClock.ID(rawValue: "fast"))
        return ReportCatalogue(
            version: 1,
            issuedDate: Date(timeIntervalSince1970: 1_700_000_000),
            reasons: [
                ReportCatalogue.Reason(id: try reasonID("spam"), title: "Spam"),
                ReportCatalogue.Reason(id: try reasonID("fake"), title: "Fake", subjects: [.item]),
                ReportCatalogue.Reason(id: try reasonID("urgent"), title: "Urgent", clockID: fast, isPinned: true)
            ],
            clocks: [ResponseClock(id: fast, acknowledgeWithin: .seconds(7_200), resolveWithin: .seconds(86_400))]
        )
    }

    static func reasonID(_ text: String) throws -> ReportCatalogue.Reason.ID {
        try #require(ReportCatalogue.Reason.ID(rawValue: text))
    }

    /// An item, such as a listing, by its identifier.
    static func item(_ text: String = "item-1") throws -> ReportSubject {
        .item(try #require(ContentID(rawValue: text)), owner: try #require(PersonID(rawValue: "owner-1")))
    }

    /// A message in a conversation.
    static func message(_ text: String = "message-1") throws -> ReportSubject {
        .message(
            try #require(ContentID(rawValue: text)),
            in: try #require(ContentID(rawValue: "conversation-1")),
            author: try #require(PersonID(rawValue: "author-1"))
        )
    }

    /// A report on `subject` for `reason`, with the person's words in it.
    static func report(
        id: String? = nil,
        on subject: ReportSubject? = nil,
        for reason: String = "spam",
        details: String = "Asked for money first",
        creationDate: Date = Date(timeIntervalSince1970: 1_767_225_600)
    ) throws -> Report {
        Report(
            id: try id.map { try #require(Report.ID(rawValue: $0)) } ?? Report.ID(),
            subject: try subject ?? item(),
            reasonID: try reasonID(reason),
            details: details,
            creationDate: creationDate
        )
    }
}
