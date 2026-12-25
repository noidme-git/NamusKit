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

    /// - Parameters:
    ///   - url: The relay's URL.
    ///   - setup: How the relay takes what it answers: isolated, sending every event at once, with no write budget, so
    ///     a refusal as too many holds back none of those that follow; or standard, pacing its writes as an app's do.
    init(url: URL, setup: PoolSetup) {
        relay = Relay(
            url: url,
            connector: server,
            networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            pacing: setup == .standard ? Relay.Pacing() : nil,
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
    let operatorRelay: PlayedRelay
    let publicRelay: PlayedRelay
    let pool: RelayPool
    /// Where the one-time keys are kept: in memory, failing when a test says so.
    let secrets = FaultInjectingSecretStore()
    /// The operator's catalogue, which the service files under, read from the catalogue's relay.
    let catalogueSource: CatalogueSource
    let service: NostrReportService

    /// The relays' sockets, once each is open.
    struct Sockets {
        let catalogue: ScriptedSocket
        let operatorRelay: ScriptedSocket
        let publicRelay: ScriptedSocket
    }

    /// - Parameters:
    ///   - delivery: How the service sends reports.
    ///   - catalogue: The app's own catalogue, which the service files under while the operator's relay holds none.
    ///   - proofOfWork: The work the service does on what it sends.
    ///   - setup: How the operator's and the public relay and their pool take what the relays answer: isolated by
    ///     default, so a relay the test has refuse an event as too many still takes the next one.
    ///   - log: Where the service logs.
    init(
        delivery: NostrReportService.Delivery = privately,
        catalogue: ReportCatalogue = fallback,
        proofOfWork: ProofOfWork? = ProofOfWork(),
        setup: PoolSetup = .isolated,
        log: Log = .disabled
    ) {
        operatorRelay = PlayedRelay(url: Self.operatorURL, setup: setup)
        publicRelay = PlayedRelay(url: Self.publicURL, setup: setup)
        pool = RelayPool(
            relays: [operatorRelay.relay, publicRelay.relay],
            health: setup == .standard ? RelayHealthPolicy() : nil,
            clock: ManualClock(),
            now: { Samples.now }
        )
        catalogueSource = CatalogueSource(
            pool: catalogueRelay.pool,
            operators: [Samples.operatorKey.publicKey],
            languages: ["en"],
            fallback: catalogue,
            store: InMemoryFileStore(),
            timeLimit: .seconds(5),
            clock: catalogueRelay.clock,
            now: { Samples.now }
        )
        service = NostrReportService(
            pool: pool,
            signer: LocalSigner(Self.reporter),
            delivery: delivery,
            catalogue: catalogueSource,
            keys: Self.keys,
            oneTimeKeys: secrets,
            proofOfWork: proofOfWork,
            clock: ManualClock(),
            now: { Samples.now },
            log: log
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
        let relays = relays ?? [sockets.operatorRelay]
        return try await file(report, copies: copies, on: sockets, answers: answers.flatMap { answer in
            relays.map { (socket: $0, answer: answer) }
        })
    }

    /// Files `report` while the catalogue's relay answers with `copies`, and each socket of `answers`, in turn,
    /// answers the next event it's sent with its answer: for relays that answer one report each in their own way.
    func file(
        _ report: Report,
        copies: [Event] = [],
        on sockets: Sockets,
        answers: [(socket: ScriptedSocket, answer: @Sendable (Event) -> RelayMessage)]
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
        for (socket, answer) in answers {
            let event = try await Self.nextEvent(on: socket)
            events.append(event)
            socket.deliver(answer(event))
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

extension Report {
    /// The number of this report's ticket.
    var ticketNumber: ReportTicket.Number {
        ReportTicket.Number(id)
    }
}
