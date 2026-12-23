import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitTesting
import Synchronization
import Testing

/// A deleted listing's photos leave the photo host once the app's relay has taken its deletion, each with its own
/// authorization, unless another of the person's listings shows the same blob; a sold listing keeps them.
extension DeletionTests {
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

    @Test func aPhotoAnotherOfThePersonsListingsShowsStaysOnThePhotoHost() async throws {
        let host = StubServer { _ in .status(200) }
        let id = try await created(contentWithPhotos(on: host))
        var second = Samples.content(details: "A second bicycle.")
        second.photos = [Listing.Photo(id: .sample("photo-3"), url: host.baseURL.appending(path: Self.otherHash))]
        _ = try await service().create(in: Samples.bicycles, second, key: .sample("write-2"))

        try await service(photos: photoHost(host)).delete(id, key: .sample("delete-1"))

        #expect(try deletions(at: host) == [Samples.blobHash: "delete"])
        await #expect(throws: ListingsError.notFound) {
            try await service(photos: photoHost(host)).delete(id, key: .sample("delete-1"))
        }
    }

    @Test func whileThePersonsOtherListingsCantBeReadADeletedListingsPhotosStay() async throws {
        let host = StubServer { _ in .status(200) }
        let id = try await created(contentWithPhotos(on: host))
        await relays.refuseReads(with: .serverUnavailable) { filters in
            filters.contains { $0.kinds == [30402] && $0.tags["d"] == nil }
        }

        await #expect(throws: ListingsError.serverUnavailable) {
            try await service(photos: photoHost(host)).delete(id, key: .sample("delete-1"))
        }

        #expect(host.requests.isEmpty)
        #expect(await relays.sentEvents(to: FakeRelays.app).map(\.kind) == [30402, .deletion])
    }

    @Test func aSoldListingKeepsItsPhotosForTheSoldCopy() async throws {
        let host = StubServer { _ in .status(200) }
        let id = try await created(contentWithPhotos(on: host))
        let sale = Listing.Closing(outcome: .completed, closedDate: Samples.now)

        _ = try await service(photos: photoHost(host)).apply(.close, to: id, closing: sale, key: .sample("move-1"))

        #expect(await relays.sentEvents(to: FakeRelays.app).last?.kind == .deletion)
        #expect(host.requests.isEmpty)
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
