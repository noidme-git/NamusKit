import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// The document the tests' operators publish: a catalogue with a version, in JSON.
struct TestCatalogue: Decodable, Sendable, Equatable {
    /// Why the tests' decoder refuses a copy.
    enum Refusal: Error {
        case notACatalogue
    }

    let version: Int

    /// The catalogue a copy holds.
    ///
    /// - Throws: ``Refusal/notACatalogue`` when its content isn't one.
    static func decode(_ event: Event) throws -> TestCatalogue {
        guard let catalogue = try? JSONDecoder().decode(Self.self, from: Data(event.content.utf8)) else {
            throw Refusal.notACatalogue
        }
        return catalogue
    }
}

/// A source of the tests' catalogue, read through a pool of one relay whose scripted server the test plays, with an
/// in-memory store and a clock the test moves.
struct DocumentHarness {
    static let identifier = "catalogue"
    static let path = "documents/catalogue.json"
    static let timeLimit = Duration.seconds(5)

    let relay = RelayHarness()
    let clock = ManualClock(startDate: fixedNow)
    let store: any FileStore
    let pool: RelayPool
    let source: OperatorDocumentSource<TestCatalogue>

    /// A harness whose source takes documents from `operators`, keeping its copy in `store`, and asks the pool's
    /// `relays`, every one by default; `silentRelays` join the pool, and never open or answer.
    init(
        operators: Set<PublicKey> = [alice.publicKey],
        relays: Set<URL>? = nil,
        silentRelays: [RelayHarness] = [],
        store: any FileStore = InMemoryFileStore(),
        log: Log = .disabled
    ) {
        self.store = store
        pool = RelayPool(relays: [relay.relay] + silentRelays.map(\.relay), clock: ManualClock())
        let clock = clock
        source = OperatorDocumentSource(
            identifier: Self.identifier,
            operators: operators,
            pool: pool,
            relays: relays,
            store: store,
            path: Self.path,
            timeLimit: Self.timeLimit,
            clock: clock,
            now: { clock.date },
            log: log,
            decode: TestCatalogue.decode
        )
    }

    /// Starts the pool, and returns its relay's socket once it's open.
    func open() async throws -> ScriptedSocket {
        await pool.start()
        let socket = try await relay.server.nextSocket()
        socket.accept()
        await relay.relay.waitUntil { $0 == .open }
        return socket
    }

    /// The next subscription the relay is asked for, past the closings of earlier ones.
    func nextRequest(on socket: ScriptedSocket) async throws -> (id: String, filters: [Filter]) {
        while true {
            if case .request(let id, let filters) = try await socket.nextClientMessage() {
                return (id, filters)
            }
        }
    }

    /// A load that the relay answers with `events`, then the end of its stored events; with the filters it asked by.
    func load(
        answering events: [Event], on socket: ScriptedSocket
    ) async throws -> (document: TestCatalogue?, filters: [Filter]) {
        let loading = Task { await source.load() }
        let (id, filters) = try await nextRequest(on: socket)
        for event in events {
            socket.deliver(.event(subscriptionID: id, event))
        }
        socket.deliver(.endOfStoredEvents(subscriptionID: id))
        return (await loading.value, filters)
    }

    /// A load that no relay answers before the time limit passes.
    func loadUnanswered(on socket: ScriptedSocket) async throws -> TestCatalogue? {
        let loading = Task { await source.load() }
        _ = try await nextRequest(on: socket)
        #expect(await eventually { clock.pendingWaits.contains(Self.timeLimit) })
        clock.advance(by: Self.timeLimit)
        return await loading.value
    }

    /// The catalogue `version` as `key` signs it, `age` before the harness's start; with `content` in place of the
    /// catalogue's JSON when given, such as one the decoder refuses.
    static func document(
        _ version: Int, by key: PrivateKey = alice, age: TimeInterval, content: String? = nil,
        identifier: String = identifier
    ) throws -> Event {
        try UnsignedEvent(
            author: key.publicKey,
            kind: .applicationData,
            tags: [.identifier(identifier)],
            content: content ?? #"{"version":\#(version)}"#,
            createdAt: fixedNow.addingTimeInterval(-age)
        ).signed(with: key)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct OperatorDocumentSourceTests {
    @Test func itAsksForTheOperatorsApplicationDataUnderItsIdentifier() async throws {
        let harness = DocumentHarness(operators: [alice.publicKey, bob.publicKey])
        let socket = try await harness.open()

        let (document, filters) = try await harness.load(
            answering: [try DocumentHarness.document(1, age: 60)], on: socket
        )

        #expect(document == TestCatalogue(version: 1))
        #expect(filters == [
            Filter(authors: [alice.publicKey, bob.publicKey], kinds: [.applicationData], tags: ["d": ["catalogue"]])
        ])
        #expect(Event.Kind.applicationData.rawValue == 30078)
    }

    @Test func itAsksOnlyTheRelaysItsTold() async throws {
        // Were the silent relay asked too, the load would wait for it, on clocks no one moves, past the time limit.
        let harness = DocumentHarness(relays: [relayURL], silentRelays: [RelayHarness(url: otherRelayURL)])
        let socket = try await harness.open()

        let (document, _) = try await harness.load(answering: [try DocumentHarness.document(1, age: 60)], on: socket)

        #expect(document == TestCatalogue(version: 1))
    }

    @Test func aDocumentFromAKeyThatIsntAnOperatorsIsIgnored() async throws {
        let store = InMemoryFileStore()
        let bobs = try DocumentHarness.document(2, by: bob, age: 10)
        let before = DocumentHarness(operators: [alice.publicKey, bob.publicKey], store: store)
        let beforeSocket = try await before.open()
        #expect(try await before.load(answering: [bobs], on: beforeSocket).document == TestCatalogue(version: 2))

        // Bob's key is no longer pinned: neither the copy kept from before nor the relay's counts.
        let harness = DocumentHarness(operators: [alice.publicKey], store: store)
        let socket = try await harness.open()
        #expect(try await harness.loadUnanswered(on: socket) == nil)
        let alices = try DocumentHarness.document(1, age: 60)
        #expect(try await harness.load(answering: [bobs, alices], on: socket).document == TestCatalogue(version: 1))
    }

    @Test func aCopyWithAnotherIdentifierIsIgnored() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        // A relay matches any `d` tag; the document's identifier is its first.
        let other = try UnsignedEvent(
            author: alice.publicKey, kind: .applicationData,
            tags: [.identifier("other"), .identifier(DocumentHarness.identifier)],
            content: #"{"version":2}"#, createdAt: fixedNow
        ).signed(with: alice)

        #expect(try await harness.load(answering: [other], on: socket).document == nil)
    }

    @Test func theNewestCopyWins() async throws {
        let harness = DocumentHarness(operators: [alice.publicKey, bob.publicKey])
        let socket = try await harness.open()
        let older = try DocumentHarness.document(1, age: 120)
        let newer = try DocumentHarness.document(2, by: bob, age: 60)
        let newest = try DocumentHarness.document(3, age: 30)

        #expect(try await harness.load(answering: [older, newest, newer], on: socket).document
            == TestCatalogue(version: 3))
    }

    @Test func ofTwoCopiesOfOneDateTheLowerIDWins() async throws {
        let harness = DocumentHarness(operators: [alice.publicKey, bob.publicKey])
        let socket = try await harness.open()
        let alices = try DocumentHarness.document(1, age: 60)
        let bobs = try DocumentHarness.document(2, by: bob, age: 60)
        // NIP-01: of two versions of one date, the one whose ID comes first in lexical order.
        let first = alices.id.hexEncodedString() < bobs.id.hexEncodedString() ? 1 : 2

        #expect(try await harness.load(answering: [alices, bobs], on: socket).document
            == TestCatalogue(version: first))
    }

    @Test func aCopyDatedFurtherAheadThanTheClockSkewAllowsIsIgnored() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        let current = try DocumentHarness.document(1, age: 60)
        let ahead = try DocumentHarness.document(2, age: -3_600)

        #expect(try await harness.load(answering: [current, ahead], on: socket).document == TestCatalogue(version: 1))
    }

    @Test func theCachedCopyIsUsedWhenNoRelayAnswersInTime() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        #expect(try await harness.load(answering: [try DocumentHarness.document(1, age: 60)], on: socket).document
            == TestCatalogue(version: 1))

        #expect(try await harness.loadUnanswered(on: socket) == TestCatalogue(version: 1))
    }

    @Test func withNoCopyAnywhereThereIsNoDocument() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()

        #expect(try await harness.loadUnanswered(on: socket) == nil)
        #expect(try await harness.load(answering: [], on: socket).document == nil)
    }

    @Test func aNewerValidCopyReplacesTheCachedOne() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        _ = try await harness.load(answering: [try DocumentHarness.document(1, age: 120)], on: socket)

        #expect(try await harness.load(answering: [try DocumentHarness.document(2, age: 60)], on: socket).document
            == TestCatalogue(version: 2))
        #expect(try await harness.loadUnanswered(on: socket) == TestCatalogue(version: 2))
    }

    @Test func anOlderCopyALoadReceivesNeverReplacesTheNewerOneAnOverlappingLoadKept() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        let older = try DocumentHarness.document(1, age: 120)
        let newer = try DocumentHarness.document(2, age: 60)
        let first = Task { await harness.source.load() }
        let firstRequest = try await harness.nextRequest(on: socket)
        let second = Task { await harness.source.load() }
        let secondRequest = try await harness.nextRequest(on: socket)

        socket.deliver(.event(subscriptionID: secondRequest.id, newer))
        socket.deliver(.endOfStoredEvents(subscriptionID: secondRequest.id))
        #expect(await second.value == TestCatalogue(version: 2))
        socket.deliver(.event(subscriptionID: firstRequest.id, older))
        socket.deliver(.endOfStoredEvents(subscriptionID: firstRequest.id))

        #expect(await first.value == TestCatalogue(version: 2))
        #expect(try await harness.loadUnanswered(on: socket) == TestCatalogue(version: 2))
    }

    @Test func anInvalidNewerCopyKeepsTheCachedOne() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        let valid = try DocumentHarness.document(1, age: 120)
        _ = try await harness.load(answering: [valid], on: socket)
        let invalid = try DocumentHarness.document(2, age: 60, content: "not a catalogue")

        #expect(try await harness.load(answering: [invalid], on: socket).document == TestCatalogue(version: 1))
        #expect(try await harness.loadUnanswered(on: socket) == TestCatalogue(version: 1))
    }

    @Test func aCachedCopyThatWasChangedIsntUsed() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        _ = try await harness.load(answering: [try DocumentHarness.document(1, age: 60)], on: socket)
        let data = try #require(try harness.store.load(DocumentHarness.path))
        let kept = try #require(String(bytes: data, encoding: .utf8))
        let changed = kept.replacingOccurrences(of: #"\"version\":1"#, with: #"\"version\":7"#)
        #expect(changed != kept)
        try harness.store.save(Data(changed.utf8), to: DocumentHarness.path)

        #expect(try await harness.loadUnanswered(on: socket) == nil)
    }

    @Test func theDataWipeRemovesTheKeptCopy() async throws {
        let harness = DocumentHarness()
        let socket = try await harness.open()
        _ = try await harness.load(answering: [try DocumentHarness.document(1, age: 60)], on: socket)
        var registry = Registry()
        harness.source.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)

        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(steps.map(\.id) == ["nostr.operator-documents:documents/catalogue.json"])
        #expect(report.isComplete)
        #expect(try harness.store.load(DocumentHarness.path) == nil)
        #expect(try await harness.loadUnanswered(on: socket) == nil)
    }

    @Test func theDataWipeStaysPendingWhenTheKeptCopyCantBeRemoved() async {
        let store = FaultInjectingFileStore()
        let harness = DocumentHarness(store: store)
        var registry = Registry()
        harness.source.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        store.fail([.remove], with: CoreError.permissionDenied)

        let report = await wipe.run()

        #expect(report.failures.map(\.stepID) == ["nostr.operator-documents:documents/catalogue.json"])
        #expect(wipe.isPending)
    }
}
