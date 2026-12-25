import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

@Suite(.timeLimit(.minutes(1)))
struct NostrReportServiceTests {
    // MARK: The catalogue

    @Test("The catalogue falls back to the app's own as the catalogue source does, when no valid copy comes")
    func theCatalogueFallsBack() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let service = harness.service
        let loading = Task { try await service.catalogue() }

        let (id, _) = try await harness.catalogueRelay.nextRequest(on: sockets.catalogue)
        sockets.catalogue.answer(id, with: [try CatalogueHarness.copy(by: Samples.stranger)])

        #expect(try await loading.value == ReportHarness.fallback)
    }

    @Test("The catalogue is the operator's signed copy when one comes")
    func theCatalogueIsTheOperatorsCopy() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let service = harness.service
        let loading = Task { try await service.catalogue() }

        let (id, _) = try await harness.catalogueRelay.nextRequest(on: sockets.catalogue)
        sockets.catalogue.answer(id, with: [try CatalogueHarness.copy()])

        let catalogue = try await loading.value
        #expect(catalogue.version == 3)
        #expect(catalogue.reasons.map(\.id) == [.sample("scam")])
    }

    // MARK: Delivered privately

    @Test("A private report is gift-wrapped to the pinned report key and sent to the operator's relay alone")
    func aPrivateReportGoesToTheReportKeyOnTheOperatorsRelay() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()

        let filing = try await harness.file(try ReportHarness.report(), on: sockets)

        let wrap = try #require(filing.events.first)
        #expect(wrap.kind == .giftWrap)
        #expect(wrap.tags(named: "p").map(\.value) == [ReportHarness.reportKey.publicKey.hexEncodedString()])
        #expect(ReportHarness.eventCount(on: sockets.publicRelay) == 0)
        let update = try filing.update()
        #expect(update.state == .sent)
        #expect(update.number == ReportTicket.Number(.sample("report-1")))
        #expect(update.date == Samples.now)
    }

    @Test("The operator opens the wrap to the reporter's NIP-56 report, sealed by the reporter")
    func theOperatorOpensTheReportersReport() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()

        let filing = try await harness.file(try ReportHarness.report(), on: sockets)

        let rumor = try await ReportHarness.rumor(in: try #require(filing.events.first))
        #expect(rumor.author == ReportHarness.reporter.publicKey)
        #expect(rumor.createdAt == Samples.now.addingTimeInterval(-30))
        let report = try ReportEvent(parsing: rumor)
        #expect(report.target == .person(Samples.seller.publicKey))
        #expect(report.category == .spam)
        #expect(report.comment == "Asked me to pay outside the app")
    }

    @Test("The report key the operator's signed catalogue announces takes the pinned key's place")
    func theAnnouncedReportKeyTakesThePinnedOnesPlace() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let announced = PrivateKey(testSeed: "announced-report-key")
        let copy = try CatalogueHarness.copy(tags: [Event.Tag("report-key", [announced.publicKey.hexEncodedString()])])

        let filing = try await harness.file(try ReportHarness.report(), copies: [copy], on: sockets)

        let wrap = try #require(filing.events.first)
        #expect(wrap.tags(named: "p").map(\.value) == [announced.publicKey.hexEncodedString()])
        #expect(try await ReportHarness.rumor(in: wrap, openedWith: announced).kind == .report)
    }

    @Test("An anonymous reason's report is sealed by a one-time key, kept under its ticket, never the reporter's")
    func anAnonymousReportIsSealedByAOneTimeKey() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let report = try ReportHarness.report("child-safety")

        let first = try await harness.file(report, on: sockets)
        let again = try await harness.file(report, on: sockets)

        let sealer = try await ReportHarness.rumor(in: try #require(first.events.first)).author
        #expect(sealer != ReportHarness.reporter.publicKey)
        #expect(try await ReportHarness.rumor(in: try #require(again.events.first)).author == sealer)
        let kept = try #require(try harness.secrets.load("moderation-nostr.one-time-keys"))
        let keys = try JSONDecoder().decode([String: Data].self, from: kept)
        let key = try PrivateKey(rawRepresentation: try #require(keys[report.ticketNumber.rawValue]))
        #expect(key.publicKey == sealer)
    }

    @Test("An anonymous reason's report that carries a contact is refused, and nothing is sent")
    func anAnonymousReportWithAContactIsRefused() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let report = try ReportHarness.report("child-safety", answers: Report.Answers(contact: "me@example.com"))

        let filing = try await harness.file(report, on: sockets, answering: [])

        #expect(filing.outcome == .failure(.refused))
        #expect(ReportHarness.eventCount(on: sockets.operatorRelay) == 0)
    }

    @Test("The wrap carries the service's proof of work")
    func theWrapCarriesTheProofOfWork() async throws {
        let harness = ReportHarness(proofOfWork: ProofOfWork(targetBits: 10))
        let sockets = try await harness.open()

        let filing = try await harness.file(try ReportHarness.report(), on: sockets)

        #expect(ProofOfWork.credit(of: try #require(filing.events.first)) == 10)
    }

    @Test("Without proof of work, the wrap is sent unmined")
    func withoutProofOfWorkTheWrapIsUnmined() async throws {
        let harness = ReportHarness(proofOfWork: nil)
        let sockets = try await harness.open()

        let filing = try await harness.file(try ReportHarness.report(), on: sockets)

        #expect(try #require(filing.events.first).tags(named: "nonce").isEmpty)
    }

    @Test("A reason the catalogue doesn't hold is refused as unknown, and nothing is sent")
    func anUnknownReasonIsRefused() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()

        let filing = try await harness.file(try ReportHarness.report("weather"), on: sockets, answering: [])

        #expect(filing.outcome == .failure(.unknownReason))
        #expect(ReportHarness.eventCount(on: sockets.operatorRelay) == 0)
    }

    // MARK: Delivered publicly

    @Test("A public report is a NIP-56 report signed by the reporter, sent to every relay")
    func aPublicReportIsSignedByTheReporter() async throws {
        let harness = ReportHarness(delivery: .publicly)
        let sockets = try await harness.open()

        let filing = try await harness.file(
            try ReportHarness.report(), on: sockets, relays: [sockets.operatorRelay, sockets.publicRelay]
        )

        #expect(try filing.update().state == .sent)
        let event = try #require(filing.events.first)
        #expect(filing.events.map(\.id) == [event.id, event.id])
        #expect(event.kind == .report)
        #expect(event.author == ReportHarness.reporter.publicKey)
        #expect(event.content == "Asked me to pay outside the app")
        #expect(event.tags == [
            Event.Tag("p", [Samples.seller.publicKey.hexEncodedString(), "spam"]),
            Event.Tag("reason", ["scam"]),
            Event.Tag("report", ["report-1"])
        ])
    }

    @Test("A public report of an anonymous reason is signed by its one-time key, not the reporter's")
    func aPublicAnonymousReportIsSignedByAOneTimeKey() async throws {
        let harness = ReportHarness(delivery: .publicly)
        let sockets = try await harness.open()

        let filing = try await harness.file(
            try ReportHarness.report("child-safety"), on: sockets, relays: [sockets.operatorRelay, sockets.publicRelay]
        )

        #expect(try #require(filing.events.first).author != ReportHarness.reporter.publicKey)
    }

    @Test(
        "A public report that carries a contact or evidence, which are the operator's alone, is refused unsent",
        arguments: [
            (Report.Answers(contact: "me@example.com"), [Evidence]()),
            (Report.Answers(), [Evidence.media(id: .sample(String(repeating: "ab", count: 32)))])
        ]
    )
    func aPublicReportWithPrivateAnswersIsRefused(answers: Report.Answers, evidence: [Evidence]) async throws {
        let harness = ReportHarness(delivery: .publicly)
        let sockets = try await harness.open()

        let filing = try await harness.file(
            try ReportHarness.report(answers: answers, evidence: evidence), on: sockets, answering: []
        )

        #expect(filing.outcome == .failure(.refused))
        #expect(ReportHarness.eventCount(on: sockets.operatorRelay) == 0)
        #expect(ReportHarness.eventCount(on: sockets.publicRelay) == 0)
    }

    @Test("A public anonymous report refused for its evidence makes and keeps no one-time key")
    func aRefusedPublicReportKeepsNoKey() async throws {
        let harness = ReportHarness(delivery: .publicly)
        let sockets = try await harness.open()
        let evidence = [Evidence.link(url: URL(string: "https://example.com/c")!)]

        let filing = try await harness.file(
            try ReportHarness.report("child-safety", evidence: evidence), on: sockets, answering: []
        )

        #expect(filing.outcome == .failure(.refused))
        #expect(try harness.secrets.load("moderation-nostr.one-time-keys") == nil)
    }

    // MARK: Appeals

    @Test("Appeals don't travel over Nostr yet: unavailable")
    func appealsAreUnavailable() async throws {
        let harness = ReportHarness()

        await #expect(throws: ModerationError.unavailable) {
            try await harness.service.appeal(ReportTicket.Number(.sample("report-1")), statement: "Please look again")
        }
    }
}
