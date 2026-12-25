import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// Trying a draft's photo's upload again, as a photo grid's Try Again does: one refused is queued again, one waiting
/// for the network goes at once, one uploaded is left as it is, and a photo no draft shows is unknown. The centre's
/// clock never moves, so nothing but the retry sends an upload again.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterPhotoRetryTests {
    typealias Photos = ListingCenterPhotoTests

    /// The state of the upload of the photo `id`; nil while the centre holds none.
    static func uploadState(_ id: Listing.Photo.ID, of center: ListingCenter) async -> ListingWrite.State? {
        await center.snapshot.write(for: .photo(id))?.state
    }

    @Test("A refused upload is queued again, and the draft records the uploaded copy")
    func refused() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Photos.emptyDraft(in: fixture)
        await fixture.service.setError(.notAllowed, for: .upload)
        let photo = try await fixture.center.addPhoto(Photos.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await eventually { await Self.uploadState(photo.id, of: fixture.center) == .failed(.notAllowed) })

        await fixture.service.setError(nil, for: .upload)
        try await fixture.center.retryUpload(of: photo.id)
        #expect(await Photos.uploaded(photo.id, in: draft.id, of: fixture.center))
        #expect(await Photos.uploads(of: fixture.service) == [photo.id, photo.id])
    }

    @Test("An upload waiting for the network goes at once, without waiting out its backoff")
    func waiting() async throws {
        let sink = InMemoryLogSink()
        let fixture = CenterFixture(log: Log(category: "test", sink: sink, minimumLevel: .debug))
        try await fixture.start()
        let draft = try await Photos.emptyDraft(in: fixture)
        await fixture.service.setError(.networkUnavailable, for: .upload)
        let photo = try await fixture.center.addPhoto(Photos.jpeg, contentType: "image/jpeg", to: draft.id)
        // The outbox has taken in the missed try once it says when it tries again.
        #expect(await eventually { sink.entries.contains { $0.message.contains(" again in ") } })
        #expect(await eventually { await Self.uploadState(photo.id, of: fixture.center) == .waiting })

        await fixture.service.setError(nil, for: .upload)
        try await fixture.center.retryUpload(of: photo.id)
        #expect(await Photos.uploaded(photo.id, in: draft.id, of: fixture.center))
        #expect(await Photos.uploads(of: fixture.service) == [photo.id, photo.id])
    }

    @Test("An uploaded photo is left as it is")
    func uploaded() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Photos.emptyDraft(in: fixture)
        let photo = try await fixture.center.addPhoto(Photos.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await Photos.uploaded(photo.id, in: draft.id, of: fixture.center))
        // The draft shows the address first; the upload ends once the outbox has its receipt.
        #expect(await eventually { await Self.uploadState(photo.id, of: fixture.center) == nil })

        try await fixture.center.retryUpload(of: photo.id)
        // A queued upload shows in the snapshot as the retry returns.
        let writes = await fixture.center.snapshot.writes.filter { $0.request == .uploadPhoto(photo.id) }
        #expect(writes.allSatisfy { $0.state == .applied })
        #expect(await Photos.uploads(of: fixture.service) == [photo.id])
    }

    @Test("A photo no draft shows is unknown")
    func unknown() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        await #expect(throws: ListingsError.notFound) {
            try await fixture.center.retryUpload(of: .sample("photo-unknown"))
        }
    }
}
