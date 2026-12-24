import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A relay at `url` that a scripted server plays, on a clock that doesn't move unless the test moves it.
struct PlayedRelay {
    let server = ScriptedServer()
    let relay: Relay

    init(url: URL) {
        relay = Relay(
            url: url,
            connector: server,
            networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            clock: ManualClock(),
            now: { Samples.now }
        )
    }

    /// The relay's socket, once the relay is open.
    func open() async throws -> ScriptedSocket {
        let socket = try await server.nextSocket()
        socket.accept()
        for await state in relay.stateUpdates() where state == .open {
            break
        }
        return socket
    }
}

/// A report service whose reports go out on a pool of two relays the test plays, the operator's and a public one, and
/// whose catalogue is read from a third, with one-time keys kept in memory and mining on a clock that never runs out.
struct ReportHarness {
    /// The person who reports.
    static let reporter = PrivateKey(testSeed: "reporter")
    /// The report key the app pins.
    static let reportKey = PrivateKey(testSeed: "report-key")
    /// The operator's relay, which private reports go to alone.
    static let operatorURL = URL(string: "wss://reports.example.com")!
    /// A public relay, which only public reports go to.
    static let publicURL = URL(string: "wss://public.example.com")!
    /// The private delivery, to the pinned report key on the operator's relay.
    static let privately = NostrReportService.Delivery.privately(to: reportKey.publicKey, relay: operatorURL)

    /// The app's people: only the seller has a key.
    static let keys = PersonKeys(
        key: { $0.rawValue == "seller" ? Samples.seller.publicKey : nil },
        person: { _ in nil }
    )

    /// The app's own catalogue: a scam reason sent as spam, and a child-safety reason filed anonymously.
    static let fallback = ReportCatalogue(
        version: 0,
        issuedDate: Samples.now,
        reasons: [
            ReportCatalogue.Reason(id: .sample("scam"), title: "Scam", extras: ["nip56": "spam"]),
            ReportCatalogue.Reason(id: .sample("child-safety"), title: "Child safety", isAnonymous: true)
        ]
    )

    let catalogueRelay = RelayHarness()
    let operatorRelay = PlayedRelay(url: operatorURL)
    let publicRelay = PlayedRelay(url: publicURL)
    let pool: RelayPool
    let secrets = InMemorySecretStore()
    let service: NostrReportService

    /// The relays' sockets, once each is open.
    struct Sockets {
        let catalogue: ScriptedSocket
        let operatorRelay: ScriptedSocket
        let publicRelay: ScriptedSocket
    }

    init(delivery: NostrReportService.Delivery = privately, proofOfWork: ProofOfWork? = ProofOfWork()) {
        pool = RelayPool(relays: [operatorRelay.relay, publicRelay.relay], clock: ManualClock(), now: { Samples.now })
        let source = CatalogueSource(
            pool: catalogueRelay.pool,
            operators: [Samples.operatorKey.publicKey],
            languages: ["en"],
            fallback: Self.fallback,
            store: InMemoryFileStore(),
            timeLimit: .seconds(5),
            clock: catalogueRelay.clock,
            now: { Samples.now }
        )
        service = NostrReportService(
            pool: pool,
            signer: LocalSigner(Self.reporter),
            delivery: delivery,
            catalogue: source,
            keys: Self.keys,
            oneTimeKeys: secrets,
            proofOfWork: proofOfWork,
            clock: ManualClock(),
            now: { Samples.now }
        )
    }

    /// Opens every relay.
    func open() async throws -> Sockets {
        let catalogue = try await catalogueRelay.open()
        await pool.start()
        return Sockets(
            catalogue: catalogue,
            operatorRelay: try await operatorRelay.open(),
            publicRelay: try await publicRelay.open()
        )
    }

    /// A report of the seller, for the reason `reason`, with `answers` and `evidence`.
    static func report(
        _ reason: String = "scam",
        id: String = "report-1",
        answers: Report.Answers = Report.Answers(),
        evidence: [Evidence] = []
    ) throws -> Report {
        Report(
            id: .sample(id),
            subject: try #require(ReportSubject.person(.sample("seller"))),
            reasonID: .sample(reason),
            details: "Asked me to pay outside the app",
            answers: answers,
            evidence: evidence,
            creationDate: Samples.now.addingTimeInterval(-30)
        )
    }

    /// What filing came to, and the events the relays were sent for it.
    struct Filing {
        let outcome: Result<ReportTicket.Update, ModerationError>
        let events: [Event]

        /// The update filing gave.
        func update() throws -> ReportTicket.Update {
            try outcome.get()
        }
    }

    /// Files `report` while the catalogue's relay answers with `copies`, and each relay in `relays` answers each event
    /// it's sent with the next of `answers`, in turn, until they run out.
    func file(
        _ report: Report,
        copies: [Event] = [],
        on sockets: Sockets,
        relays: [ScriptedSocket]? = nil,
        answering answers: [@Sendable (Event) -> RelayMessage] = [ReportHarness.accepted]
    ) async throws -> Filing {
        let service = service
        let filing = Task { () async -> Result<ReportTicket.Update, ModerationError> in
            do throws(ModerationError) {
                return .success(try await service.file(report))
            } catch {
                return .failure(error)
            }
        }
        let (id, _) = try await catalogueRelay.nextRequest(on: sockets.catalogue)
        sockets.catalogue.answer(id, with: copies)
        var events: [Event] = []
        for answer in answers {
            for socket in relays ?? [sockets.operatorRelay] {
                let event = try await Self.nextEvent(on: socket)
                events.append(event)
                socket.deliver(answer(event))
            }
        }
        return Filing(outcome: await filing.value, events: events)
    }

    /// The relay's OK for an event it takes.
    static let accepted: @Sendable (Event) -> RelayMessage = { answer($0, isAccepted: true) }

    /// The relay's OK for an event, taken or refused, with `message`.
    static func answer(_ event: Event, isAccepted: Bool, _ message: String = "") -> RelayMessage {
        .eventResult(eventID: event.id, isAccepted: isAccepted, reason: RelayReason(message))
    }

    /// The next event published on `socket`, past any other message.
    static func nextEvent(on socket: ScriptedSocket) async throws -> Event {
        while true {
            guard case .text(let text) = try await socket.nextSentMessage() else { continue }
            if case .event(let event) = try ClientMessage(parsing: text) {
                return event
            }
        }
    }

    /// How many events were published on `socket`.
    static func eventCount(on socket: ScriptedSocket) -> Int {
        socket.sentMessages.count { message in
            guard case .text(let text) = message, case .event? = try? ClientMessage(parsing: text) else { return false }
            return true
        }
    }

    /// The rumor in `wrap`, opened with `key`.
    static func rumor(in wrap: Event, openedWith key: PrivateKey = reportKey) async throws -> UnsignedEvent {
        try await GiftWrapping().unwrap(wrap, with: LocalSigner(key))
    }
}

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

extension Report {
    /// The number of this report's ticket.
    var ticketNumber: ReportTicket.Number {
        ReportTicket.Number(id)
    }
}
