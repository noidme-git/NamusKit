import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// A draft's photos upload as they're added, each through the outbox under a key of its own, and the draft records
/// each uploaded copy. A submit waits for the uploads still running, and a photo removed, or a draft discarded, takes
/// its uploaded copies and files with it.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterPhotoTests {
    static let jpeg = Data(repeating: 0xFF, count: 64)

    /// A draft of a new bicycle with no photos, kept by the fixture's centre.
    static func emptyDraft(in fixture: CenterFixture) async throws -> ListingDraft {
        var content = CenterFixture.content
        content.photos = []
        return try await fixture.draft(content)
    }

    /// The photo `id` as the draft `draftID` shows it now; nil when it doesn't.
    static func shown(_ id: Listing.Photo.ID, in draftID: ListingDraft.ID, of center: ListingCenter) async
        -> Listing.Photo? {
        await center.snapshot.drafts.first { $0.id == draftID }?.content.photos.first { $0.id == id }
    }

    /// Waits until the draft `draftID` records the uploaded copy of the photo `id`.
    static func uploaded(_ id: Listing.Photo.ID, in draftID: ListingDraft.ID, of center: ListingCenter) async -> Bool {
        await eventually { await shown(id, in: draftID, of: center)?.url != nil }
    }

    /// The photos the backend was asked to upload, call by call.
    static func uploads(of service: InMemoryListingService) async -> [Listing.Photo.ID] {
        await service.requests.compactMap { request in
            guard case .upload(let id, _) = request else { return nil }
            return id
        }
    }

    /// The photos the backend was asked to delete, call by call.
    static func deletes(of service: InMemoryListingService) async -> [Listing.Photo.ID] {
        await service.requests.compactMap { request in
            guard case .deletePhoto(let id, _) = request else { return nil }
            return id
        }
    }

    @Test("A photo uploads as it's added, under a key of its own, and the draft records the uploaded copy")
    func uploadsWhenAdded() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        await fixture.service.hold(.upload)
        let photo = try await fixture.center.addPhoto(
            Self.jpeg, contentType: "image/jpeg", caption: "Side", to: draft.id
        )
        #expect(photo.url == nil)
        let upload = try #require(await fixture.center.snapshot.write(for: .photo(photo.id)))
        #expect(upload.request == .uploadPhoto(photo.id))

        await fixture.service.release(.upload)
        #expect(await fixture.center.outcome(of: upload.id) == .applied)
        let shown = try #require(await Self.shown(photo.id, in: draft.id, of: fixture.center))
        #expect(shown.url != nil)
        #expect(shown.caption == "Side")
        #expect(await fixture.service.requests.filter { $0.kind == .upload } == [.upload(photo.id, key: upload.id)])
        #expect(await fixture.center.photoData(photo.id) == Self.jpeg)
    }

    @Test("A submit waits for the uploads still running, then sends the listing with every uploaded copy, once")
    func submitWaitsForUploads() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        let first = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await Self.uploaded(first.id, in: draft.id, of: fixture.center))
        await fixture.service.hold(.upload)
        let second = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await eventually { await Self.uploads(of: fixture.service) == [first.id, second.id] })

        let write = try await fixture.center.submit(draft.id)
        #expect(await fixture.center.snapshot.write(for: .draft(draft.id))?.state == .waiting)
        await fixture.service.release(.upload)
        #expect(await fixture.center.outcome(of: write) == .applied)
        let listing = try #require(await fixture.center.snapshot.ownListings.first)
        #expect(listing.content.photos.map(\.id) == [first.id, second.id])
        #expect(listing.content.photos.allSatisfy { $0.url != nil })
        #expect(await Self.uploads(of: fixture.service) == [first.id, second.id])
        #expect(await fixture.service.requests.filter { $0.kind == .create } == [
            .create(in: Samples.bicycles, key: write)
        ])
        #expect(await fixture.center.photoData(first.id) == nil)
        #expect(await Self.deletes(of: fixture.service).isEmpty)
    }

    @Test("A draft saved from a copy made before an upload landed keeps the uploaded copy")
    func saveKeepsUploadedCopy() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        await fixture.service.hold(.upload)
        let photo = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        var edited = try #require(await fixture.center.snapshot.drafts.first { $0.id == draft.id })
        await fixture.service.release(.upload)
        #expect(await Self.uploaded(photo.id, in: draft.id, of: fixture.center))

        edited.content.title = "Road bicycle, 58 cm frame"
        try await fixture.center.saveDraft(edited)
        #expect(await Self.shown(photo.id, in: draft.id, of: fixture.center)?.url != nil)
        #expect(await Self.uploads(of: fixture.service) == [photo.id])
    }

    @Test("A photo removed from a draft has its uploaded copy deleted and its file removed")
    func removedPhotoDeleted() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        let kept = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        let removed = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/png", to: draft.id)
        #expect(await Self.uploaded(kept.id, in: draft.id, of: fixture.center))
        #expect(await Self.uploaded(removed.id, in: draft.id, of: fixture.center))

        var edited = try #require(await fixture.center.snapshot.drafts.first { $0.id == draft.id })
        edited.content.photos.removeAll { $0.id == removed.id }
        try await fixture.center.saveDraft(edited)
        #expect(await eventually { await Self.deletes(of: fixture.service) == [removed.id] })
        #expect(await eventually { await fixture.center.snapshot.writes.isEmpty })
        #expect(await fixture.center.photoData(removed.id) == nil)
        #expect(await fixture.center.photoData(kept.id) == Self.jpeg)
    }

    @Test("A discarded draft has its photos' uploaded copies deleted and their files removed")
    func discardedDraftDeletesUploads() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        let first = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        let second = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await Self.uploaded(first.id, in: draft.id, of: fixture.center))
        #expect(await Self.uploaded(second.id, in: draft.id, of: fixture.center))

        await fixture.center.discardDraft(draft.id)
        #expect(await eventually { Set(await Self.deletes(of: fixture.service)) == [first.id, second.id] })
        #expect(await eventually { await fixture.center.snapshot.writes.isEmpty })
        #expect(try fixture.store.contentsOfDirectory(at: "listings/photos").isEmpty)
    }

    @Test("A photo removed while its upload is under way has its copy deleted once the upload lands")
    func removedDuringUpload() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        await fixture.service.hold(.upload)
        let photo = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await eventually { await Self.uploads(of: fixture.service) == [photo.id] })

        var edited = try #require(await fixture.center.snapshot.drafts.first { $0.id == draft.id })
        edited.content.photos = []
        try await fixture.center.saveDraft(edited)
        await fixture.service.release(.upload)
        #expect(await eventually { await Self.deletes(of: fixture.service) == [photo.id] })
        #expect(await eventually { await fixture.center.snapshot.writes.isEmpty })
        #expect(await fixture.center.photoData(photo.id) == nil)
    }

    @Test("A photo removed before its upload is sent isn't uploaded, and nothing is deleted")
    func removedBeforeUpload() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        await fixture.center.stop()
        let photo = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await fixture.center.snapshot.write(for: .photo(photo.id))?.state == .waiting)

        var edited = try #require(await fixture.center.snapshot.drafts.first { $0.id == draft.id })
        edited.content.photos = []
        try await fixture.center.saveDraft(edited)
        #expect(await fixture.center.snapshot.write(for: .photo(photo.id)) == nil)
        #expect(await fixture.center.photoData(photo.id) == nil)

        try await fixture.center.start()
        let other = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await Self.uploaded(other.id, in: draft.id, of: fixture.center))
        #expect(await Self.uploads(of: fixture.service) == [other.id])
        #expect(await Self.deletes(of: fixture.service).isEmpty)
    }

    @Test(
        "A delete the backend answers with no copy to delete is done",
        arguments: [ListingsError.notFound, .unsupported]
    )
    func deleteOfMissingCopyIsDone(error: ListingsError) async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        let photo = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await Self.uploaded(photo.id, in: draft.id, of: fixture.center))
        await fixture.service.setError(error, for: .deletePhoto)

        await fixture.center.discardDraft(draft.id)
        #expect(await eventually { await Self.deletes(of: fixture.service) == [photo.id] })
        #expect(await eventually { await fixture.center.snapshot.writes.isEmpty })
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

    @Test("A photo whose bytes are gone fails its upload, and with it the submit, and the draft keeps the reason")
    func missingPhotoBytes() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        var content = CenterFixture.content
        content.photos = [Listing.Photo(id: .sample("photo-9"))]
        let draft = try await fixture.draft(content)
        let write = try await fixture.center.submit(draft.id)
        #expect(await fixture.center.outcome(of: write) == .failed(.notFound))
        #expect(await fixture.center.snapshot.drafts.first?.refusal == .notFound)
        #expect(await fixture.center.snapshot.write(for: .photo(.sample("photo-9")))?.state == .failed(.notFound))
        #expect(await fixture.service.requests.contains { $0.kind == .create } == false)
    }

    // MARK: Smaller copies

    @Test("A submit sent while its photos upload sends each with the address of its smaller copy")
    func submitKeepsSmallerCopies() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        await fixture.service.hold(.upload)
        let photo = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        let write = try await fixture.center.submit(draft.id)
        await fixture.service.release(.upload)
        #expect(await fixture.center.outcome(of: write) == .applied)
        let listing = try #require(await fixture.center.snapshot.ownListings.first)
        let sent = try #require(listing.content.photos.first { $0.id == photo.id })
        #expect(sent.thumbnailURL != nil)
        #expect(sent.thumbnailURL != sent.url)
    }

    @Test("A draft saved from a copy made before an upload landed keeps its smaller copy, and a deletion names it")
    func saveAndDeleteKeepSmallerCopies() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await Self.emptyDraft(in: fixture)
        await fixture.service.hold(.upload)
        let kept = try await fixture.center.addPhoto(Self.jpeg, contentType: "image/jpeg", to: draft.id)
        let removed = try await fixture.center.addPhoto(
            Self.jpeg, contentType: "image/jpeg", caption: "Side", to: draft.id
        )
        var edited = try #require(await fixture.center.snapshot.drafts.first { $0.id == draft.id })
        await fixture.service.release(.upload)
        #expect(await Self.uploaded(kept.id, in: draft.id, of: fixture.center))
        #expect(await Self.uploaded(removed.id, in: draft.id, of: fixture.center))
        let uploaded = try #require(await Self.shown(removed.id, in: draft.id, of: fixture.center))

        await fixture.service.hold(.deletePhoto)
        edited.content.photos.removeAll { $0.id == removed.id }
        try await fixture.center.saveDraft(edited)
        #expect(await Self.shown(kept.id, in: draft.id, of: fixture.center)?.thumbnailURL != nil)
        let deletion = Listing.Photo(id: removed.id, url: uploaded.url, thumbnailURL: uploaded.thumbnailURL)
        #expect(uploaded.thumbnailURL != nil)
        #expect(await eventually {
            await fixture.center.snapshot.writes.contains { $0.request == .deletePhoto(deletion) }
        })
        await fixture.service.release(.deletePhoto)
    }
}
