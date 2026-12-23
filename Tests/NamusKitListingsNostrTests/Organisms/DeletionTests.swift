import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Synchronization
import Testing

/// How a listing leaves the relays: a NIP-09 deletion to every relay that took it and every relay listed now, a sale
/// published as sold everywhere before its deletion, a relay that hasn't taken the deletion sent it again, alone,
/// when the change is sent again, even after a relaunch, and a deleted listing's photos deleted from the photo host.
@Suite(.timeLimit(.minutes(1)))
struct DeletionTests {
    let relays = FakeRelays()
    let store = InMemoryFileStore()
    let moment = Moment()
    let categories: CategoryTree

    init() throws {
        categories = try Samples.categories()
    }

    func service(
        mirrors: Set<URL> = [FakeRelays.mirror],
        photos: BlossomClient? = nil,
        log: Log = .disabled
    ) -> NostrListingService {
        let moment = moment
        return .testing(
            relays: relays, store: store, categories: categories, mirrors: mirrors, photos: photos,
            now: { moment.now }, log: log
        )
    }

    /// The seller's listing, created through a service that copies it to `mirrors`.
    func created(
        _ content: ListingContent = Samples.content(),
        mirrors: Set<URL> = [FakeRelays.mirror]
    ) async throws -> Listing.ID {
        try await service(mirrors: mirrors).create(in: Samples.bicycles, content, key: .sample("write-1")).id
    }

    @Test func aDeletionNamesTheListingAndGoesToEveryRelayThatTookItAndEveryRelayListedNow() async throws {
        let id = try await created(mirrors: [FakeRelays.mirror])
        let published = try #require(await relays.sentEvents(to: FakeRelays.app).last)
        moment.advance(by: 60)

        try await service(mirrors: [FakeRelays.secondMirror]).delete(id, key: .sample("delete-1"))

        let deletion = try #require(await relays.sentEvents(to: FakeRelays.app).last)
        #expect(deletion.kind == .deletion)
        #expect(deletion.tags.map(\.fields) == [
            ["e", published.id.hexEncodedString()], ["a", id.rawValue], ["k", "30402"]
        ])
        #expect(deletion.createdAt == moment.now)
        for relay in [FakeRelays.mirror, FakeRelays.secondMirror] {
            #expect(await relays.sentEvents(to: relay).last?.id == deletion.id)
        }
    }

    @Test func aSaleGoesOutAsSoldToEveryRelayBeforeItsDeletion() async throws {
        let id = try await created(mirrors: [FakeRelays.mirror])
        moment.advance(by: 60)
        let sale = Listing.Closing(outcome: .completed, closedDate: moment.now)

        let sold = try await service(mirrors: [FakeRelays.secondMirror])
            .apply(.close, to: id, closing: sale, key: .sample("move-1"))

        #expect(sold.state == .closed)
        #expect(sold.closing?.outcome == .completed)
        let atApp = await relays.sentEvents(to: FakeRelays.app)
        #expect(atApp.map(\.kind) == [30402, 30402, .deletion])
        let soldVersion = atApp[1]
        #expect(soldVersion.tags(named: "status").first?.value == "sold")
        let expiry = try #require(soldVersion.tags(named: "expiration").first?.value.flatMap(TimeInterval.init))
        #expect(expiry <= moment.now.addingTimeInterval(7 * 86_400).timeIntervalSince1970)
        #expect(atApp[2].tags(named: "e").first?.value == soldVersion.id.hexEncodedString())
        #expect(atApp[2].createdAt >= soldVersion.createdAt)
        #expect(await relays.sentEvents(to: FakeRelays.mirror).map(\.id) == atApp.map(\.id))
        #expect(await relays.sentEvents(to: FakeRelays.secondMirror).map(\.id) == Array(atApp.map(\.id).dropFirst()))
        await #expect(throws: ListingsError.notFound) {
            try await service().listing(id)
        }
    }

    @Test func aRelayThatRefusesTheDeletionGetsItAgainAloneWhenTheChangeIsSentAgain() async throws {
        let id = try await created()
        let service = service()
        await relays.answer(FakeRelays.mirror, .refused(RelayReason("error: try later")))

        let error = await #expect(throws: ListingsError.self) {
            try await service.delete(id, key: .sample("delete-1"))
        }
        #expect(error?.isRetryable == true)
        moment.advance(by: 60)
        try await service.delete(id, key: .sample("delete-1"))

        let atApp = await relays.sentEvents(to: FakeRelays.app)
        let atMirror = await relays.sentEvents(to: FakeRelays.mirror)
        #expect(atApp.map(\.kind) == [30402, .deletion])
        #expect(atMirror.map(\.kind) == [30402, .deletion, .deletion])
        #expect(atMirror[1].id == atApp[1].id)
        #expect(atMirror[2].id == atApp[1].id)
    }

    @Test func aDeletionUnderWayGoesOnAfterARelaunch() async throws {
        let id = try await created()
        await relays.answer(FakeRelays.mirror, .timedOut)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await service().delete(id, key: .sample("delete-1"))
        }

        try await service(mirrors: []).delete(id, key: .sample("delete-1"))

        #expect(await relays.sentEvents(to: FakeRelays.app).map(\.kind) == [30402, .deletion])
        let atMirror = await relays.sentEvents(to: FakeRelays.mirror)
        #expect(atMirror.map(\.kind) == [30402, .deletion, .deletion])
        #expect(atMirror[1].id == atMirror[2].id)
        await #expect(throws: ListingsError.notFound) {
            try await service().delete(id, key: .sample("delete-2"))
        }
    }

    @Test func aSaleUnderWayGoesOnAfterARelaunchAndGivesTheSoldListing() async throws {
        let id = try await created()
        await relays.answer(FakeRelays.mirror, .accepted(RelayReason("")), .refused(RelayReason("error: busy")))
        let sale = Listing.Closing(outcome: .completed, closedDate: Samples.now)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await service().apply(.close, to: id, closing: sale, key: .sample("move-1"))
        }

        let sold = try await service().apply(.close, to: id, closing: sale, key: .sample("move-1"))

        #expect(sold.state == .closed)
        #expect(sold.closing?.outcome == .completed)
        #expect(await relays.sentEvents(to: FakeRelays.app).map(\.kind) == [30402, 30402, .deletion])
        #expect(await relays.sentEvents(to: FakeRelays.mirror).map(\.kind) == [30402, 30402, .deletion, .deletion])
    }

    @Test func theAppsRelaysRefusalOfTheDeletionIsTheKitsError() async throws {
        let id = try await created()
        await relays.answer(FakeRelays.app, .refused(RelayReason("rate-limited: slow down")))

        await #expect(throws: ListingsError.rateLimited(retryAfter: nil)) {
            try await service().delete(id, key: .sample("delete-1"))
        }
        try await service().delete(id, key: .sample("delete-1"))

        let atApp = await relays.sentEvents(to: FakeRelays.app)
        #expect(atApp.map(\.kind) == [30402, .deletion, .deletion])
        #expect(atApp[1].id == atApp[2].id)
    }

    @Test func aRelayNothingReachesIsLeftOutRatherThanWaitedFor() async throws {
        let id = try await created(mirrors: [FakeRelays.mirror, FakeRelays.secondMirror])
        await relays.makeUnreachable(FakeRelays.secondMirror)

        try await service(mirrors: []).delete(id, key: .sample("delete-1"))

        #expect(await relays.sentEvents(to: FakeRelays.mirror).last?.kind == .deletion)
    }

    @Test func aRefusingRelayIsLoggedByItsHostAlone() async throws {
        let sink = InMemoryLogSink()
        let log = Log(
            category: "app", sink: sink, minimumLevel: .debug, redactor: Redactor(salt: Data(0..<32)),
            now: { .distantPast }
        )
        let id = try await created(mirrors: [FakeRelays.mirror, FakeRelays.secondMirror])
        await relays.answer(FakeRelays.secondMirror, .refused(RelayReason("blocked: the seller's road bicycle")))

        _ = try? await service(mirrors: [], log: log).delete(id, key: .sample("delete-1"))

        let messages = sink.entries.map(\.message)
        #expect(messages.contains { $0.contains("second.example.net") })
        for message in messages {
            #expect(!message.contains("wss://"), "\(message)")
            #expect(!message.contains("/listings"), "\(message)")
            #expect(!message.contains("bicycle"), "\(message)")
            #expect(!message.contains(id.rawValue), "\(message)")
        }
    }

    // MARK: Photos

    /// The SHA-256 of "other": a second blob's address.
    static let otherHash = "d9298a10d1b0735837dc4bd85dac641b0f3cef27a47e5d53a54f2f3f5b2fcffa"

    /// A client for the fake photo host `host`, which tries each request once.
    func photoHost(_ host: StubServer) -> BlossomClient {
        let moment = moment
        return BlossomClient(
            servers: [host.baseURL], route: host.makeRoute(), retryPolicy: .never, timeout: nil,
            clock: ImmediateClock(), now: { moment.now }
        )
    }

    /// The sample bicycle with two photos on `host`: "hello" and "other".
    func contentWithPhotos(on host: StubServer) -> ListingContent {
        var content = Samples.content()
        content.photos = [
            Listing.Photo(id: .sample("photo-1"), url: host.baseURL.appending(path: Samples.blobHash)),
            Listing.Photo(id: .sample("photo-2"), url: host.baseURL.appending(path: "\(Self.otherHash).jpg"))
        ]
        return content
    }

    /// The blobs the host was asked to delete, by the hash each request's authorization names, with its verb.
    func deletions(at host: StubServer) throws -> [String: String] {
        var deleted: [String: String] = [:]
        for request in host.requests where request.method == .delete {
            let header = try #require(request.value(forHTTPHeaderField: "Authorization"))
            let json = try #require(Data(base64Encoded: String(header.dropFirst("Nostr ".count))))
            let authorization = try Event(parsing: json)
            #expect(authorization.kind == .blobAuthorization)
            #expect(authorization.author == Samples.seller.publicKey)
            let hash = try #require(authorization.tags(named: "x").first?.value)
            #expect(request.url.lastPathComponent == hash)
            deleted[hash] = authorization.tags(named: "t").first?.value
        }
        return deleted
    }

    @Test func aDeletedListingsPhotosLeaveThePhotoHostEachWithItsOwnAuthorization() async throws {
        let host = StubServer { _ in .status(200) }
        let id = try await created(contentWithPhotos(on: host))

        try await service(photos: photoHost(host)).delete(id, key: .sample("delete-1"))

        #expect(await relays.sentEvents(to: FakeRelays.app).last?.kind == .deletion)
        #expect(try deletions(at: host) == [Samples.blobHash: "delete", Self.otherHash: "delete"])
        #expect(host.requests.count == 2)
    }

    @Test func whileTheAppsRelayHasntTakenTheDeletionThePhotosStay() async throws {
        let host = StubServer { _ in .status(200) }
        let id = try await created(contentWithPhotos(on: host))
        await relays.answer(FakeRelays.app, .refused(RelayReason("rate-limited: slow down")))

        await #expect(throws: ListingsError.rateLimited(retryAfter: nil)) {
            try await service(photos: photoHost(host)).delete(id, key: .sample("delete-1"))
        }

        #expect(host.requests.isEmpty)
    }

    @Test func aPhotoTheHostDidntDeleteGoesAloneWhenTheChangeIsSentAgainAfterARelaunch() async throws {
        let outage = Outage()
        let host = StubServer { request in
            request.url.lastPathComponent == Self.otherHash && outage.isOngoing ? .status(503) : .status(200)
        }
        let id = try await created(contentWithPhotos(on: host))

        await #expect(throws: ListingsError.serverUnavailable) {
            try await service(photos: photoHost(host)).delete(id, key: .sample("delete-1"))
        }
        outage.end()
        try await service(photos: photoHost(host)).delete(id, key: .sample("delete-1"))

        let paths = host.requests.map(\.url.lastPathComponent)
        #expect(paths.filter { $0 == Self.otherHash }.count == 2)
        #expect(paths.filter { $0 == Samples.blobHash }.count == 1)
        #expect(await relays.sentEvents(to: FakeRelays.app).map(\.kind) == [30402, .deletion])
        #expect(await relays.sentEvents(to: FakeRelays.mirror).map(\.kind) == [30402, .deletion])
        await #expect(throws: ListingsError.notFound) {
            try await service(photos: photoHost(host)).delete(id, key: .sample("delete-2"))
        }
    }

    @Test func aSoldListingKeepsItsPhotosForTheSoldCopy() async throws {
        let host = StubServer { _ in .status(200) }
        let id = try await created(contentWithPhotos(on: host))
        let sale = Listing.Closing(outcome: .completed, closedDate: Samples.now)

        _ = try await service(photos: photoHost(host)).apply(.close, to: id, closing: sale, key: .sample("move-1"))

        #expect(await relays.sentEvents(to: FakeRelays.app).last?.kind == .deletion)
        #expect(host.requests.isEmpty)
    }

    // MARK: A relay the pool has none for

    @Test func thePoolReachesARelayItHasNoneForThroughOneTheAppMakes() async throws {
        let server = ScriptedServer()
        let clock = ManualClock()
        let dropped = URL(string: "wss://dropped.example.org")!
        let made = Relay(
            url: dropped, connector: server, networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            clock: clock, now: { Samples.now }
        )
        let relays = PoolRelays(pool: RelayPool(), makeRelay: { _ in made })
        let deletion = try UnsignedEvent.deletion(
            addresses: [EventAddress(kind: 30402, author: Samples.seller.publicKey, identifier: "write-1")!],
            by: Samples.seller.publicKey, createdAt: Samples.now
        ).signed(with: Samples.seller)

        async let outcomes = relays.publish(deletion, to: [dropped])
        let socket = try await server.nextSocket()
        socket.accept()
        guard case .text(let sent) = try await socket.nextSentMessage(),
              case .event(let event) = try ClientMessage(parsing: sent) else {
            Issue.record("The relay sent something other than the event")
            return
        }
        socket.deliver(.text(RelayMessage.eventResult(eventID: event.id, isAccepted: true, reason: RelayReason(""))
            .encoded()))

        #expect(await outcomes == [dropped: .accepted(RelayReason(""))])
        #expect(event.id == deletion.id)
        #expect(await PoolRelays(pool: RelayPool()).publish(deletion, to: [dropped]).isEmpty)
    }
}

/// An outage of a fake host, which a test ends.
private final class Outage: Sendable {
    private let state = Mutex(true)

    /// Whether the outage goes on.
    var isOngoing: Bool {
        state.withLock { $0 }
    }

    /// Ends the outage.
    func end() {
        state.withLock { $0 = false }
    }
}
