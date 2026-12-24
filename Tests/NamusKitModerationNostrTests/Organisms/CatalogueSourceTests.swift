import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A catalogue source, read through a pool of one relay the test plays, with an in-memory store and a clock the test
/// moves.
struct CatalogueHarness {
    static let timeLimit = Duration.seconds(5)

    let relay = RelayHarness()
    let source: CatalogueSource

    /// A source of the operator's catalogue in `languages`, requiring `required`, keeping its copy in `store`.
    init(
        languages: [String] = ["en"],
        required: Set<ReportCatalogue.Reason.ID> = [],
        store: any FileStore = InMemoryFileStore()
    ) {
        let clock = relay.clock
        source = CatalogueSource(
            pool: relay.pool,
            operators: [Samples.operatorKey.publicKey],
            languages: languages,
            requiring: required,
            fallback: Self.fallback,
            store: store,
            timeLimit: Self.timeLimit,
            clock: clock,
            now: { Samples.now }
        )
    }

    /// The app's own catalogue, which serves when the operator's can't.
    static let fallback = ReportCatalogue(
        version: 0,
        issuedDate: Samples.now,
        reasons: [ReportCatalogue.Reason(id: .sample("other"), title: "Something else")]
    )

    /// A catalogue document in English and Hindi, with one reason, version `version`.
    static func document(version: Int = 3) -> String {
        #"""
        {"v": 1, "version": \#(version), "issuedDate": 1799990000, "languages": ["en", "hi"],
         "reasons": [{"id": "scam", "title": {"en": "Scam", "hi": "धोखा"}, "subjects": ["item", "message"]}]}
        """#
    }

    /// `content` as a catalogue `key` signed `age` seconds before the samples' moment.
    static func copy(
        _ content: String = document(),
        by key: PrivateKey = Samples.operatorKey,
        age: TimeInterval = 60
    ) throws -> Event {
        try UnsignedEvent(
            author: key.publicKey,
            kind: .applicationData,
            tags: [.identifier("report-catalogue")],
            content: content,
            createdAt: Samples.now.addingTimeInterval(-age)
        ).signed(with: key)
    }

    /// The catalogue, loaded while the relay answers with `events`, then the end of its stored events.
    func load(answering events: [Event], on socket: ScriptedSocket) async throws -> ReportCatalogue {
        let source = source
        let reading = Task { await source.load() }
        let (id, _) = try await relay.nextRequest(on: socket)
        socket.answer(id, with: events)
        return await reading.value
    }
}

@Suite(.timeLimit(.minutes(1)))
struct CatalogueSourceTests {
    @Test(
        "The operator's copy is read in the first of the person's languages it offers, else in its first",
        arguments: [(["hi", "en"], "धोखा"), (["ta", "en-IN"], "Scam"), (["ta"], "Scam")]
    )
    func languageChoice(languages: [String], title: String) async throws {
        let harness = CatalogueHarness(languages: languages)
        let socket = try await harness.relay.open()

        let catalogue = try await harness.load(answering: [try CatalogueHarness.copy()], on: socket)

        #expect(catalogue.version == 3)
        #expect(catalogue.reasons.map(\.title) == [title])
    }

    @Test("It asks for the operator's application data under the identifier report-catalogue")
    func asksForTheCatalogue() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()

        let reading = Task { await harness.source.load() }
        let (id, filters) = try await harness.relay.nextRequest(on: socket)
        socket.answer(id, with: [])
        _ = await reading.value

        #expect(filters == [
            Filter(
                authors: [Samples.operatorKey.publicKey],
                kinds: [.applicationData],
                tags: ["d": ["report-catalogue"]]
            )
        ])
    }

    @Test("A copy that isn't a catalogue falls back to the app's own")
    func badCopyFallsBack() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()

        let catalogue = try await harness.load(answering: [try CatalogueHarness.copy("not a catalogue")], on: socket)

        #expect(catalogue == CatalogueHarness.fallback)
    }

    @Test("A copy a key the app doesn't pin signed falls back to the app's own")
    func strangersCopyFallsBack() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()

        let catalogue = try await harness.load(
            answering: [try CatalogueHarness.copy(by: Samples.stranger)], on: socket
        )

        #expect(catalogue == CatalogueHarness.fallback)
    }

    @Test("A copy whose signature is broken falls back to the app's own")
    func forgedCopyFallsBack() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()

        let source = harness.source
        let reading = Task { await source.load() }
        let (id, _) = try await harness.relay.nextRequest(on: socket)
        socket.deliverForged(try CatalogueHarness.copy(), for: id)
        socket.deliver(.endOfStoredEvents(subscriptionID: id))

        #expect(await reading.value == CatalogueHarness.fallback)
    }

    @Test("A copy without a reason the app requires falls back to the app's own")
    func missingRequiredReasonFallsBack() async throws {
        let harness = CatalogueHarness(required: [.sample("spam")])
        let socket = try await harness.relay.open()

        let catalogue = try await harness.load(answering: [try CatalogueHarness.copy()], on: socket)

        #expect(catalogue == CatalogueHarness.fallback)
    }

    @Test("When no relay answers in time, the copy kept from before serves, read in the person's languages")
    func keptCopyServes() async throws {
        let store = InMemoryFileStore()
        let first = CatalogueHarness(languages: ["en"], store: store)
        let firstSocket = try await first.relay.open()
        _ = try await first.load(answering: [try CatalogueHarness.copy()], on: firstSocket)
        await first.relay.pool.stop()

        let later = CatalogueHarness(languages: ["hi"], store: store)
        let socket = try await later.relay.open()
        let source = later.source
        let reading = Task { await source.load() }
        _ = try await later.relay.nextRequest(on: socket)
        let clock = later.relay.clock
        #expect(await eventually { clock.pendingWaits.contains(CatalogueHarness.timeLimit) })
        clock.advance(by: CatalogueHarness.timeLimit)

        let catalogue = await reading.value
        #expect(catalogue.version == 3)
        #expect(catalogue.reasons.map(\.title) == ["धोखा"])
    }
}
