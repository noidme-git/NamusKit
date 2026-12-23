import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// A draft's photos wait on the device until the listing is submitted, upload before it each under a key of its own,
/// and their files go once nothing shows them.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterPhotoTests {
    static let jpeg = Data(repeating: 0xFF, count: 64)

    @Test("Photos upload before the listing that shows them, each under its own key, once")
    func uploadBeforeCreate() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        var content = CenterFixture.content
        content.photos = []
        let draft = try await fixture.draft(content)
        let first = try await fixture.center.addPhoto(
            Self.jpeg, contentType: "image/jpeg", caption: "Side", to: draft.id
        )
        let second = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(first.url == nil)
        #expect(await fixture.center.photoData(first.id) == Self.jpeg)

        let write = try await fixture.center.submit(draft.id)
        #expect(await fixture.center.outcome(of: write) == .applied)
        let firstKey = try #require(ListingWrite.ID(rawValue: "\(write.rawValue)/\(first.id.rawValue)"))
        let secondKey = try #require(ListingWrite.ID(rawValue: "\(write.rawValue)/\(second.id.rawValue)"))
        #expect(await fixture.service.requests.filter { [.upload, .create].contains($0.kind) } == [
            .upload(first.id, key: firstKey),
            .upload(second.id, key: secondKey),
            .create(in: Samples.bicycles, key: write)
        ])
        let listing = try #require(await fixture.center.snapshot.ownListings.first)
        #expect(listing.content.photos.map(\.id) == [first.id, second.id])
        #expect(listing.content.photos.allSatisfy { $0.url != nil })
        #expect(listing.content.photos.first?.caption == "Side")
        #expect(await fixture.center.photoData(first.id) == nil)
    }

    @Test("A photo removed from a draft, or a draft discarded, takes its photos' files with it")
    func removedPhotoFileGoes() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        var draft = try await fixture.draft()
        let kept = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        let removed = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/png", to: draft.id)
        draft = try #require(await fixture.center.snapshot.drafts.first)

        draft.content.photos.removeAll { $0.id == removed.id }
        try await fixture.center.saveDraft(draft)
        #expect(await fixture.center.photoData(removed.id) == nil)
        #expect(await fixture.center.photoData(kept.id) == Self.jpeg)

        await fixture.center.discardDraft(draft.id)
        #expect(await fixture.center.photoData(kept.id) == nil)
        #expect(try fixture.store.contentsOfDirectory(at: "listings/photos").isEmpty)
    }

    @Test("A photo over the policy's size is refused, and the draft keeps its photos")
    func oversizePhotoRefused() async throws {
        let fixture = CenterFixture(policy: ListingCenter.Policy(maximumPhotoByteCount: 64))
        try await fixture.start()
        let draft = try await fixture.draft()
        await #expect(throws: ListingsError.invalid([ListingProblem(.photos, .tooLong(maximum: 64))])) {
            try await fixture.center.addPhoto(Data(count: 65), contentType: "image/jpeg", to: draft.id)
        }
        _ = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await fixture.center.snapshot.drafts.first?.content.photos.count == draft.content.photos.count + 1)
    }

    @Test("A photo whose bytes are gone fails the submit, and the draft keeps the reason")
    func missingPhotoBytes() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        var content = CenterFixture.content
        content.photos = [Listing.Photo(id: .sample("photo-9"))]
        let draft = try await fixture.draft(content)
        let write = try await fixture.center.submit(draft.id)
        #expect(await fixture.center.outcome(of: write) == .failed(.notFound))
        #expect(await fixture.center.snapshot.drafts.first?.refusal == .notFound)
        #expect(await fixture.service.requests.contains { $0.kind == .create } == false)
    }
}
