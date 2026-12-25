import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Synchronization
import Testing

/// A block store over relays the test plays, the sample relay alone by default, keeping its files in memory, for the
/// person `owner`.
struct BlockStoreHarness {
    /// The person whose list it is.
    static let owner = PrivateKey(testSeed: "blocker")
    /// The person the app knows as "friend", whose key is the seller's.
    static let friend = PersonID.sample("friend")
    /// The person the app knows as "neighbour", whose key is the stranger's.
    static let neighbour = PersonID.sample("neighbour")
    /// Someone the app knows no key for.
    static let keyless = PersonID.sample("someone-without-a-key")
    /// A note, by its event ID.
    static let note = Event.ID.sample(repeating: "42")
    /// A tag another app keeps in the list, which names no item of the block list: a person with a petname.
    static let petname = Event.Tag("p", [Samples.operatorKey.publicKey.hexEncodedString(), "", "a name"])
    /// Another tag another app keeps in the list: a note with the relay it's on.
    static let noteWithRelay = Event.Tag("e", [note.hexEncodedString(), "wss://notes.example.com"])

    /// The app's people: the friend and the neighbour have keys.
    static let keys = PersonKeys(
        key: { person in
            switch person.rawValue {
            case "friend": Samples.seller.publicKey
            case "neighbour": Samples.stranger.publicKey
            default: nil
            }
        },
        person: { key in
            switch key {
            case Samples.seller.publicKey: friend
            case Samples.stranger.publicKey: neighbour
            default: nil
            }
        }
    )

    let relay: RelayHarness
    let files: InMemoryFileStore
    let store: NostrBlockListStore

    /// - Parameters:
    ///   - privacy: Where new items go on the relays.
    ///   - files: Where the store keeps the device's copies.
    ///   - signer: The owner's signer: their key in memory, unless a test plays one kept elsewhere.
    ///   - pool: How the pool merges subscriptions: its defaults, unless a test sets its own.
    ///   - urls: The pool's relays, in its order: the sample relay alone by default.
    ///   - setup: How the relays and the pool take what the relays answer: isolated by default.
    ///   - now: The date the store dates the list from.
    ///   - log: Where the store logs.
    init(
        privacy: NostrBlockListStore.Privacy = .private,
        files: InMemoryFileStore = InMemoryFileStore(),
        signer: any NostrSigner = LocalSigner(BlockStoreHarness.owner),
        pool: RelayPool.Configuration = RelayPool.Configuration(),
        relays urls: [URL] = [Samples.relayURL],
        setup: PoolSetup = .isolated,
        now: Date = Samples.now,
        log: Log = .disabled
    ) {
        relay = RelayHarness(urls: urls, configuration: pool, setup: setup)
        self.files = files
        store = NostrBlockListStore(
            pool: relay.pool,
            signer: signer,
            keys: Self.keys,
            store: files,
            privacy: privacy,
            now: { now },
            log: log
        )
    }

    /// The relay's socket and the store's subscription, once the store has loaded and asked the relay for the list.
    struct Started {
        let socket: ScriptedSocket
        let subscription: String
        let filters: [Filter]
        let loaded: BlockList.Snapshot?
    }

    /// Opens the relay, loads the store, answers the request it makes for the list with `stored`, and, as a block list
    /// does before it saves, takes the change the newest of them comes in as, when there's one; gives that change once
    /// the store has the relay's whole copy, so a save goes to the relay at once.
    func started(answering stored: [Event]) async throws -> (started: Started, change: BlockList.Snapshot?) {
        let changes = store.remoteChanges()
        let started = try await started()
        started.socket.answer(started.subscription, with: stored)
        var change: BlockList.Snapshot?
        if !stored.isEmpty {
            var iterator = changes.makeAsyncIterator()
            change = await iterator.next()
        }
        try #require(await hasEveryCopy())
        return (started, change)
    }

    /// Waits until every relay the store asked has sent its copy of the list, or closed the request, and the store has
    /// done what that set off; gives whether that came before the suite's time limit.
    func hasEveryCopy() async -> Bool {
        let store = store
        return await eventually {
            guard await store.isCaughtUp else { return false }
            return await !store.isPublishing
        }
    }

    /// Opens the relay, loads the store, and gives the request the store makes for the list.
    func started() async throws -> Started {
        let socket = try await relay.open()
        let loaded = try await store.load()
        let (id, filters) = try await relay.nextRequest(on: socket)
        return Started(socket: socket, subscription: id, filters: filters, loaded: loaded)
    }

    /// Saves `snapshot` while the relay answers the list it's sent with `answer`, and gives that list.
    func save(
        _ snapshot: BlockList.Snapshot,
        on socket: ScriptedSocket,
        answering answer: @escaping @Sendable (Event) -> RelayMessage = ReportHarness.accepted
    ) async throws -> Event {
        let store = store
        let saving = Task { try await store.save(snapshot) }
        let event = try await ReportHarness.nextEvent(on: socket)
        socket.deliver(answer(event))
        try await saving.value
        return event
    }

    /// Saves `snapshot` where the store should send nothing, and gives whether the save ended. A save that sent the
    /// list after all waits for the relay's answer, which never comes: the suite's time limit ends this wait then, and
    /// the save is cancelled, so the test fails instead of the run hanging.
    func saveSendingNothing(_ snapshot: BlockList.Snapshot) async -> Bool {
        let store = store
        let ended = Flag()
        let saving = Task {
            try? await store.save(snapshot)
            ended.raise()
        }
        let didEnd = await eventually { ended.isRaised }
        saving.cancel()
        return didEnd
    }

    /// A list of the owner's, made by another of their devices or apps, dated `age` seconds before now.
    static func list(
        public publicItems: [ListEvent.Item] = [],
        private privateItems: [ListEvent.Item] = [],
        age: TimeInterval = 60
    ) async throws -> Event {
        let signer = LocalSigner(owner)
        let list = ListEvent(kind: .muteList, publicItems: publicItems, privateItems: privateItems)
        let date = Samples.now.addingTimeInterval(-age)
        return try await list.unsigned(sealedBy: signer, createdAt: date).signed(by: signer)
    }

    /// A list of the owner's whose private items another app sealed with NIP-04, which the kit doesn't open.
    static func listSealedWithNIP04(public publicItems: [ListEvent.Item]) throws -> Event {
        let event = UnsignedEvent(
            author: owner.publicKey,
            kind: .muteList,
            tags: publicItems.map(\.tag),
            content: "c2VhbGVkIGVsc2V3aGVyZQ==?iv=aXYxMjM0NTY3ODkwMTIzNA==",
            createdAt: Samples.now.addingTimeInterval(-60)
        )
        return try event.signed(with: owner)
    }

    /// The list `event` holds, opened with the owner's key.
    static func opened(_ event: Event) async throws -> ListEvent {
        try await ListEvent(opening: event, with: LocalSigner(owner))
    }

    /// A snapshot blocking `items`, each blocked `age` seconds before now.
    static func snapshot(_ items: [BlockList.Item], age: TimeInterval = 30) -> BlockList.Snapshot {
        let date = Samples.now.addingTimeInterval(-age)
        return BlockList.Snapshot(items: Dictionary(uniqueKeysWithValues: items.map { ($0, date) }), updatedDate: date)
    }

    /// The note as a block list's subject.
    static var noteSubject: BlockList.Item {
        .subject(Samples.contentID(note))
    }
}

/// A fact one task raises and another reads.
private final class Flag: Sendable {
    private let state = Mutex(false)

    var isRaised: Bool { state.withLock { $0 } }

    func raise() {
        state.withLock { $0 = true }
    }
}
