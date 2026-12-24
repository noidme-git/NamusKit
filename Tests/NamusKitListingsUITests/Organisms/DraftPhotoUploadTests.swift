import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import Testing

/// Each photo of the draft shows its upload through PhotoSlotGrid's upload control: waiting, on its way, failed with
/// Try Again, and gone once the backend keeps it. The uploads start as the photos are added, through the centre over
/// the in-memory service, so it sits with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DraftPhotoUploadTests {
    /// The upload state the grid shows for the draft's only photo; nil while it has none.
    static func shownUpload(_ model: ListingDraftModel) -> TransferState? {
        model.photos.wrappedValue.first?.upload
    }

    @Test("A photo shows its upload on its way, then complete once the backend keeps it, with its address")
    func uploading() async throws {
        let fixture = try await DraftFixture.make()
        await fixture.service.hold(.upload)
        try await fixture.model.addPhoto(Data([1]), contentType: "image/jpeg")

        #expect(Self.shownUpload(fixture.model) != .complete)
        #expect(await eventually { Self.shownUpload(fixture.model) == .transferring(progress: nil) })

        await fixture.service.release(.upload)
        #expect(await eventually { Self.shownUpload(fixture.model) == .complete })
        #expect(fixture.model.draft.content.photos.first?.url != nil)
    }

    @Test("A change kept while a photo is being added keeps the photo too, its bytes with it")
    func editWhileAdding() async throws {
        let store = GatedFileStore(holding: "/photos/")
        let fixture = try await DraftFixture.make(store: store)
        let model = fixture.model
        let adding = Task { try await model.addPhoto(Data([1]), contentType: "image/jpeg") }
        for await _ in store.held {
            break
        }

        // The centre is keeping the photo's bytes: the person writes a title and the autosave comes due.
        model.text(.title).wrappedValue = "Road bicycle"
        await fixture.clock.waitForStartedSleeps(count: 1)
        fixture.clock.advance(by: .seconds(1))
        // Turns for the autosave to reach the centre where it doesn't wait for the photo; where it waits, as it must,
        // the expectations below hold however many turns go by.
        for _ in 0..<20 {
            await Task.yield()
        }
        store.open()
        try await adding.value
        await model.flush()

        let kept = try #require(await fixture.kept)
        #expect(kept.content.title == "Road bicycle")
        #expect(kept.content.photos.count == 1)
        #expect(kept.content.photos.map(\.id) == model.draft.content.photos.map(\.id))
        let photo = try #require(kept.content.photos.first)
        #expect(await fixture.center.photoData(photo.id) == Data([1]))
    }

    @Test("A refused upload shows as failed, and Try Again uploads it")
    func refusedThenRetried() async throws {
        let fixture = try await DraftFixture.make()
        await fixture.service.setError(.notAllowed, for: .upload)
        try await fixture.model.addPhoto(Data([1]), contentType: "image/jpeg")
        #expect(await eventually { Self.shownUpload(fixture.model) == .failed })

        await fixture.service.setError(nil, for: .upload)
        let id = try #require(fixture.model.photos.wrappedValue.first?.id)
        fixture.model.retryUpload(of: id)

        #expect(Self.shownUpload(fixture.model) == .waiting)
        #expect(await eventually { Self.shownUpload(fixture.model) == .complete })
        #expect(await fixture.kept?.content.photos.first?.url != nil)
    }

    @Test("Try Again sends an upload waiting for the network at once, without waiting out its backoff")
    func waitingThenRetried() async throws {
        let fixture = try await DraftFixture.make()
        await fixture.service.setError(.networkUnavailable, for: .upload)
        try await fixture.model.addPhoto(Data([1]), contentType: "image/jpeg")
        #expect(await eventually {
            await fixture.service.requests.contains { $0.kind == .upload }
                && Self.shownUpload(fixture.model) == .waiting
        })

        // The centre's clock never moves, so only Try Again sends it again; it's tapped until the outbox has taken
        // in the missed try.
        await fixture.service.setError(nil, for: .upload)
        let id = try #require(fixture.model.photos.wrappedValue.first?.id)
        #expect(await eventually {
            fixture.model.retryUpload(of: id)
            return Self.shownUpload(fixture.model) == .complete
        })
    }

    @Test("An uploaded photo shows complete, and Try Again on it sends nothing")
    func uploadedAlready() async throws {
        let fixture = try await DraftFixture.make()
        try await fixture.model.addPhoto(Data([1]), contentType: "image/jpeg")
        #expect(await eventually { Self.shownUpload(fixture.model) == .complete })
        let uploads = await fixture.service.requests.count { $0.kind == .upload }

        let id = try #require(fixture.model.photos.wrappedValue.first?.id)
        fixture.model.retryUpload(of: id)
        #expect(Self.shownUpload(fixture.model) == .complete)
        #expect(await fixture.service.requests.count { $0.kind == .upload } == uploads)
    }
}
