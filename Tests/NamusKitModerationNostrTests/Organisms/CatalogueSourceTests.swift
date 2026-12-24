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

    /// A source of the operator's catalogue in `languages`, requiring `required`, keeping its copy in `directory` of
    /// `store`, and logging to `log`.
    init(
        languages: [String] = ["en"],
        required: Set<ReportCatalogue.Reason.ID> = [],
        store: any FileStore = InMemoryFileStore(),
        directory: String = "operator-feed",
        log: Log = .disabled
    ) {
        let clock = relay.clock
        source = CatalogueSource(
            pool: relay.pool,
            operators: [Samples.operatorKey.publicKey],
            languages: languages,
            requiring: required,
            fallback: Self.fallback,
            store: store,
            directory: directory,
            timeLimit: Self.timeLimit,
            clock: clock,
            now: { Samples.now },
            log: log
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

    /// `content` as a catalogue `key` signed `age` seconds before the samples' moment, with `tags` after its `d` tag.
    static func copy(
        _ content: String = document(),
        by key: PrivateKey = Samples.operatorKey,
        age: TimeInterval = 60,
        tags: [Event.Tag] = []
    ) throws -> Event {
        try UnsignedEvent(
            author: key.publicKey,
            kind: .applicationData,
            tags: [.identifier("report-catalogue")] + tags,
            content: content,
            createdAt: Samples.now.addingTimeInterval(-age)
        ).signed(with: key)
    }

    /// Runs `read` while the relay answers its request with `events`, then the end of its stored events.
    func answering<Result: Sendable>(
        _ events: [Event],
        on socket: ScriptedSocket,
        _ read: @escaping @Sendable (CatalogueSource) async -> Result
    ) async throws -> Result {
        let source = source
        let reading = Task { await read(source) }
        let (id, _) = try await relay.nextRequest(on: socket)
        socket.answer(id, with: events)
        return await reading.value
    }

    /// The catalogue, loaded while the relay answers with `events`.
    func load(answering events: [Event], on socket: ScriptedSocket) async throws -> ReportCatalogue {
        try await answering(events, on: socket) { await $0.load() }
    }

    /// How many subscriptions the relay has been asked for on `socket`.
    static func requestCount(on socket: ScriptedSocket) -> Int {
        socket.sentMessages.count { message in
            guard case .text(let text) = message, case .request? = try? ClientMessage(parsing: text) else {
                return false
            }
            return true
        }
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

    @Test("The report key is read from the catalogue's report-key tag")
    func reportKeyRead() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()
        let reportKey = PrivateKey(testSeed: "report-desk").publicKey
        let copy = try CatalogueHarness.copy(tags: [Event.Tag("report-key", [reportKey.hexEncodedString()])])

        let key = try await harness.answering([copy], on: socket) { await $0.reportKey() }

        #expect(key == reportKey)
    }

    @Test("The report key is the one the copy the last load read announces: the relays are asked once for both")
    func reportKeyFromTheLastLoad() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()
        let reportKey = PrivateKey(testSeed: "report-desk").publicKey
        let copy = try CatalogueHarness.copy(tags: [Event.Tag("report-key", [reportKey.hexEncodedString()])])
        _ = try await harness.load(answering: [copy], on: socket)

        let key = await harness.source.reportKey()

        #expect(key == reportKey)
        #expect(CatalogueHarness.requestCount(on: socket) == 1)
    }

    @Test(
        "A report-key tag that holds no key is ignored, and the catalogue still serves",
        arguments: [[], [""], ["abc"], [String(repeating: "f", count: 64)], [PrivateKey(testSeed: "report-desk")
            .publicKey.hexEncodedString().uppercased()]]
    )
    func malformedReportKeyIgnored(values: [String]) async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()
        let copy = try CatalogueHarness.copy(tags: [Event.Tag("report-key", values)])

        let key = try await harness.answering([copy], on: socket) { await $0.reportKey() }
        let catalogue = try await harness.load(answering: [copy], on: socket)

        #expect(key == nil)
        #expect(catalogue.version == 3)
    }

    @Test("A data wipe removes the copy the source kept, in whichever directory it keeps it")
    func dataWipeRemovesTheKeptCopy() async throws {
        let store = InMemoryFileStore()
        let harness = CatalogueHarness(store: store, directory: "catalogues")
        let socket = try await harness.relay.open()
        _ = try await harness.load(answering: [try CatalogueHarness.copy()], on: socket)
        #expect(try store.contentsOfDirectory(at: "catalogues") == ["report-catalogue.json"])
        var registry = Registry()
        harness.source.register(into: &registry)

        let report = await DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore()).run()

        #expect(report.succeeded == ["moderation-nostr.catalogue"])
        #expect(try store.contentsOfDirectory(at: "catalogues").isEmpty)
    }

    @Test("After a data wipe, the report key isn't the wiped copy's: the source reads again")
    func wipeForgetsTheLastCopy() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()
        let reportKey = PrivateKey(testSeed: "report-desk").publicKey
        let copy = try CatalogueHarness.copy(tags: [Event.Tag("report-key", [reportKey.hexEncodedString()])])
        _ = try await harness.load(answering: [copy], on: socket)
        var registry = Registry()
        harness.source.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore()).run()

        let key = try await harness.answering([], on: socket) { await $0.reportKey() }

        #expect(key == nil)
    }

    @Test("A catalogue without a report-key tag announces no key, so the report service keeps its pinned one")
    func noReportKey() async throws {
        let harness = CatalogueHarness()
        let socket = try await harness.relay.open()

        let key = try await harness.answering([try CatalogueHarness.copy()], on: socket) { await $0.reportKey() }

        #expect(key == nil)
    }
}
