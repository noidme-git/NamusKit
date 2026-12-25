import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import Testing

/// An anonymous report stays anonymous: whether a ticket is sealed by its one-time key is settled the first time it is,
/// never by a later catalogue, which the operator the anonymity hides the reporter from signs.
extension NostrReportServiceTests {
    /// A catalogue the operator signs whose child-safety reason is no longer anonymous.
    static let childSafetyNamed = """
        {"v": 1, "version": 4, "issuedDate": 1799990000, "languages": ["en"],
         "reasons": [{"id": "child-safety", "title": {"en": "Child safety"}, "subjects": ["person"]}]}
        """

    @Test("A report sealed by its one-time key is sealed by it again when the catalogue no longer keeps it anonymous")
    func anAnonymousReportStaysAnonymous() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let report = try ReportHarness.report("child-safety")
        // Not "rate-limited:", which holds the relay's next writes on its clock, as the pool's pacing says.
        let notNow: @Sendable (Event) -> RelayMessage = {
            ReportHarness.answer($0, isAccepted: false, "error: the database is down")
        }
        let first = try await harness.file(report, on: sockets, answering: [notNow])
        let named = try CatalogueHarness.copy(Self.childSafetyNamed)

        let again = try await harness.file(report, copies: [named], on: sockets)
        let newReport = try ReportHarness.report("child-safety", id: "report-2")
        let new = try await harness.file(newReport, copies: [named], on: sockets)

        #expect(first.outcome == .failure(.unavailable))
        let sealedFirst = try await ReportHarness.rumor(in: try #require(first.events.first)).author
        #expect(sealedFirst != ReportHarness.reporter.publicKey)
        #expect(try again.update().state == .sent)
        #expect(try await ReportHarness.rumor(in: try #require(again.events.first)).author == sealedFirst)
        let sealedNew = try await ReportHarness.rumor(in: try #require(new.events.first)).author
        #expect(sealedNew == ReportHarness.reporter.publicKey, "The new copy no longer keeps the reason anonymous")
    }

    @Test("A report filed under an anonymous reason is sealed by a one-time key, though a new catalogue came before it")
    func aReportFiledAnonymouslyGoesAnonymously() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let source = harness.catalogueSource
        let desk = ReportDesk(
            service: harness.service, catalogueSource: { await source.load() }, store: InMemoryFileStore(),
            clock: ManualClock(), now: { Samples.now }
        )
        try await desk.start()

        // The desk files it under the app's own catalogue, whose child-safety reason is anonymous.
        let filing = Task { try await desk.file(try ReportHarness.report("child-safety")) }
        let (filed, _) = try await harness.catalogueRelay.nextRequest(on: sockets.catalogue)
        sockets.catalogue.answer(filed, with: [])
        _ = try await filing.value
        // As it's sent, the operator's signed catalogue no longer keeps that reason anonymous.
        let (sending, _) = try await harness.catalogueRelay.nextRequest(on: sockets.catalogue)
        sockets.catalogue.answer(sending, with: [try CatalogueHarness.copy(Self.childSafetyNamed)])
        let wrap = try await ReportHarness.nextEvent(on: sockets.operatorRelay)
        sockets.operatorRelay.deliver(ReportHarness.accepted(wrap))

        #expect(try await ReportHarness.rumor(in: wrap).author != ReportHarness.reporter.publicKey)
    }

    @Test("While the one-time keys can't be read, no report is sealed by the reporter's key: it waits")
    func aReportWaitsWhileTheOneTimeKeysCantBeRead() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        harness.secrets.fail([.load], with: CoreError.deviceLocked)
        let relay = sockets.operatorRelay

        let filing = try await withThrowingTaskGroup(of: Void.self) { group in
            // The relay takes whatever it's sent, so filing ends however the service decides.
            group.addTask { await Self.takeEveryEvent(on: relay) }
            let filing = try await harness.file(try ReportHarness.report(), on: sockets, answering: [])
            group.cancelAll()
            return filing
        }

        #expect(filing.outcome == .failure(.storeFailed))
        #expect(ReportHarness.eventCount(on: relay) == 0)
    }

    @Test("A report whose ticket has no one-time key is sealed by the reporter, and makes no key")
    func aNamedReportMakesNoKey() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()

        let filing = try await harness.file(try ReportHarness.report(), on: sockets)

        let sealer = try await ReportHarness.rumor(in: try #require(filing.events.first)).author
        #expect(sealer == ReportHarness.reporter.publicKey)
        #expect(try harness.secrets.load("moderation-nostr.one-time-keys") == nil)
    }

    /// Takes every event `socket` is sent, until the task is cancelled.
    static func takeEveryEvent(on socket: ScriptedSocket) async {
        while let event = try? await ReportHarness.nextEvent(on: socket) {
            socket.deliver(ReportHarness.accepted(event))
        }
    }
}
