import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

// What the log coverage of the report desk shares: a capturing log, personal data, and an operator that answers late.

/// A log over an in-memory sink that writes every level, and the checks on what it holds.
struct DeskLogCheck {
    let sink = InMemoryLogSink()

    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, now: { .distantPast })
    }

    /// A desk over the in-memory operator that writes to this log, with the sample catalogue unless another is given.
    func fixture(
        limits: ReportDesk.Limits = ReportDesk.Limits(),
        files: FaultInjectingFileStore = FaultInjectingFileStore(),
        catalogue: ReportCatalogue? = nil
    ) throws -> DeskFixture {
        try DeskFixture(limits: limits, files: files, catalogue: catalogue, log: log)
    }

    /// Expects an entry under `category` at each level whose message holds each fragment.
    func expect(
        _ expected: [(level: LogLevel, fragment: String)],
        under category: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let entries = sink.entries
        for (level, fragment) in expected {
            let found = entries.contains { entry in
                entry.level == level && entry.category == category && entry.message.contains(fragment)
            }
            #expect(found, "No \(level) entry under \(category) says \"\(fragment)\"", sourceLocation: sourceLocation)
        }
    }

    /// Expects entries, each under one of the desk's categories, and none showing the person's data or an identifier
    /// in the clear.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let forbidden = try DeskPersonal.forbidden
        let entries = sink.entries
        let categories = LogCoverage.loggingTypes["ReportDesk"] ?? []
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in forbidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// The personal data the tests feed through the desk: every piece names "zebra", and the reports' numbers and digests
/// are worked out from them.
enum DeskPersonal {
    static let details = "Zebra asked for money first"
    static let longDetails = String(repeating: "Zebra again. ", count: 200)
    static let statement = "Zebra was only joking"
    static let contact = "Ring zebra after six"

    /// The number of a ticket no desk holds.
    static var stranger: ReportTicket.Number {
        get throws {
            ReportTicket.Number(try #require(Report.ID(rawValue: "zebra-stranger")))
        }
    }

    /// A decision on the reports `fixture`'s operator decides, with the operator's words for it, open to appeal for a
    /// day from now.
    static func decision(_ fixture: DeskFixture) -> ModerationDecision {
        ModerationDecision(
            outcome: .removed,
            reasons: [ModerationDecision.Reason(id: "zebra-reason", title: "Zebra", details: details)],
            decisionDate: fixture.clock.date,
            appeal: ModerationDecision.Appeal(deadlineDate: fixture.clock.date + 86_400, state: .open)
        )
    }

    /// The text no entry may hold: the person's words and every identifier, the reports' numbers and digests.
    static var forbidden: [String] {
        get throws {
            var forbidden = ["zebra", "Zebra"]
            for id in ["zebra-report-1", "zebra-report-2", "zebra-report-3", "zebra-report-4", "zebra-stranger"] {
                let number = ReportTicket.Number(try #require(Report.ID(rawValue: id))).rawValue
                forbidden += [number, number.replacing("-", with: "")]
            }
            forbidden.append(try report().recordDigest)
            return forbidden
        }
    }

    static func item() throws -> ReportSubject {
        .item(try #require(ContentID(rawValue: "zebra-item-1")), owner: PersonID(rawValue: "zebra-owner-1"))
    }

    static func message() throws -> ReportSubject {
        .message(
            try #require(ContentID(rawValue: "zebra-message-1")),
            in: try #require(ContentID(rawValue: "zebra-conversation-1")),
            author: try #require(PersonID(rawValue: "zebra-author-1"))
        )
    }

    static func person() throws -> ReportSubject {
        let person = try #require(PersonID(rawValue: "zebra-person-1"))
        return try #require(ReportSubject.person(person))
    }

    /// A report holding every piece of personal data a report carries.
    static func report(
        id: String = "zebra-report-1",
        on subject: ReportSubject? = nil,
        for reason: String = "spam",
        details: String = details
    ) throws -> Report {
        var report = try DeskSamples.report(id: id, on: subject ?? item(), for: reason, details: details)
        report.answers = Report.Answers(isOnBehalf: true, contact: contact, links: [
            try #require(URL(string: "https://zebra.example/listing"))
        ])
        let message = try #require(ContentID(rawValue: "zebra-message-1"))
        report.evidence = [.message(id: message, proof: Data("zebra".utf8))]
        return report
    }
}

/// An operator whose answer to a report comes only when the test gives it, whatever becomes of the task that asked, as
/// a request already on the network does.
actor LateOperator: ReportService {
    let base: InMemoryReportService
    private var waiting: [CheckedContinuation<ReportTicket.Number?, Never>] = []

    init(catalogue: ReportCatalogue) {
        base = InMemoryReportService(catalogue: catalogue)
    }

    /// How many reports wait for their answer.
    var waitingCount: Int {
        waiting.count
    }

    /// Answers the report that waits longest, with its own number, or with `number`.
    func answer(numbered number: ReportTicket.Number? = nil) {
        guard !waiting.isEmpty else { return }
        waiting.removeFirst().resume(returning: number)
    }

    func catalogue() async throws(ModerationError) -> ReportCatalogue {
        try await base.catalogue()
    }

    func file(_ report: Report) async throws(ModerationError) -> ReportTicket.Update {
        let number = await withCheckedContinuation { waiting.append($0) }
        var answer = try await base.file(report)
        if let number {
            answer.number = number
        }
        return answer
    }

    func appeal(_ number: ReportTicket.Number, statement: String) async throws(ModerationError) {
        try await base.appeal(number, statement: statement)
    }
}
