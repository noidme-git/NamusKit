import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitMedia
import NamusKitPlaces
import Testing

/// A marketplace of area posts with a photo host: what it hands the host is what it prepared, and the photos nothing
/// shows any more come off the host.
@Suite(.timeLimit(.minutes(1)))
struct AreaListingServicePhotoTests {
    @Test("An upload is prepared before it's published: downscaled, re-encoded and with no place in it")
    func uploadPreparesBeforePublishing() async throws {
        let fixture = AreaPhotoFixture()
        let original = PhotoSamples.cameraPhoto()
        #expect(PhotoSamples.hasPlace(original), "the sample must carry a place")

        let photo = try await fixture.service.upload(
            Listing.Photo.Upload(id: .sample("photo-1"), data: original, contentType: "image/jpeg"),
            key: .sample("upload-1")
        )

        let published = try #require(await fixture.published().first)
        #expect(await fixture.published().count == 1)
        #expect(published.image.data != original)
        #expect(PhotoSamples.hasPlace(published.image.data) == false)
        #expect(published.metadata == .removeAll)
        #expect(published.image.pixelSize.longerSide == 1_600)
        #expect(published.image.data.count <= 500_000)
        #expect(published.image.format == .jpeg)
        #expect(published.thumbnail?.pixelSize.longerSide == 400)
        #expect(published.placeholder == nil)
        #expect(photo.id == .sample("photo-1"))
        let url = try #require(photo.url)
        let thumbnailURL = try #require(photo.thumbnailURL)
        #expect(await fixture.host.files[url] == published.image.data)
        #expect(await fixture.host.files[thumbnailURL] == published.thumbnail?.data)
    }

    @Test("Only what the service prepared reaches the host: bytes that aren't a photo, or metadata kept, are refused")
    func onlyPreparedPhotosReachTheHost() async throws {
        let fixture = AreaPhotoFixture()
        let notAPhoto = Listing.Photo.Upload(
            id: .sample("photo-1"),
            data: Data("not a photo".utf8),
            contentType: "image/jpeg"
        )
        var policy = AreaListingService.Policy.standard
        policy.photoSettings.metadata = .removeLocation
        let keeping = AreaPhotoFixture(policy: policy)
        let unreadable = ListingProblem(.photos, .rejected(code: "unreadable", message: nil))

        await #expect(throws: ListingsError.invalid([unreadable])) {
            try await fixture.service.upload(notAPhoto, key: .sample("upload-1"))
        }
        await #expect(throws: ListingsError.notAllowed) {
            try await keeping.uploaded(1)
        }

        #expect(await fixture.host.requests.isEmpty)
        #expect(await keeping.host.requests.isEmpty)
    }

    @Test(
        "The host's failures are the marketplace's",
        arguments: [
            (MediaError.hostUnavailable, ListingsError.networkUnavailable),
            (.hostRefused, .notAllowed),
            (.rateLimited(retryAfter: .seconds(30)), .rateLimited(retryAfter: .seconds(30))),
            (.unauthorized, .unauthorized),
            (.tooLarge, .invalid([ListingProblem(.photos, .rejected(code: "too-large", message: nil))])),
            (.cancelled, .networkUnavailable)
        ]
    )
    func hostErrorMapping(failure: MediaError, expected: ListingsError) async {
        let fixture = AreaPhotoFixture()
        await fixture.host.setError(failure)

        await #expect(throws: expected) { try await fixture.uploaded(1) }
    }

    @Test("An upload sent again, even after a relaunch, gets its first answer and isn't published again")
    func uploadSentAgainKeepsItsAnswer() async throws {
        let fixture = AreaPhotoFixture()
        let upload = Listing.Photo.Upload(
            id: .sample("photo-1"),
            data: PhotoSamples.cameraPhoto(),
            contentType: "image/jpeg"
        )

        let first = try await fixture.service.upload(upload, key: .sample("upload-1"))
        let again = try await fixture.relaunched().upload(upload, key: .sample("upload-1"))

        #expect(again == first)
        #expect(await fixture.published().count == 1)
    }

    @Test("Deleting a listing takes its photos off the host; one the host doesn't take down goes once its wait is over")
    func deleteRemovesBlobsAndRetriesFailures() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        await fixture.host.setError(.hostUnavailable)

        try await fixture.service.delete(listing.id, key: .sample("write-2"))

        #expect(await fixture.area.posts.isEmpty)
        #expect(await fixture.removals().count == 2)
        #expect(await fixture.host.files.count == 4)

        await fixture.host.setError(nil)
        fixture.clock.advance(by: .seconds(60))
        try await fixture.relaunched().delete(listing.id, key: .sample("write-3"))

        #expect(await fixture.host.files.isEmpty)
        #expect(await Set(fixture.host.removed.map(\.url)) == Set(listing.content.photos.compactMap(\.url)))
        let removals = await fixture.removals().count
        try await fixture.service.delete(listing.id, key: .sample("write-4"))
        #expect(await fixture.removals().count == removals)
    }

    @Test("Deleting a photo takes it off the host and the journal; one the host keeps goes once its wait is over")
    func deletePhotoRemovesBlobAndEntry() async throws {
        let fixture = AreaPhotoFixture()
        let photo = try await fixture.uploaded(1)
        let url = try #require(photo.url)
        await fixture.host.setError(.hostUnavailable)

        await #expect(throws: ListingsError.networkUnavailable) {
            try await fixture.service.deletePhoto(photo, key: .sample("write-1"))
        }
        #expect(await fixture.host.files.count == 2)

        await fixture.host.setError(nil)
        fixture.clock.advance(by: .seconds(60))
        _ = try await fixture.uploaded(2)

        #expect(await fixture.host.removed.map(\.url) == [url])
        #expect(await fixture.host.files.count == 2)
        let removals = await fixture.removals().count
        try await fixture.service.deletePhoto(photo, key: .sample("write-2"))
        #expect(await fixture.removals().count == removals)
    }

    @Test("A photo one of the owner's listings shows can't be deleted, and stays on the host")
    func deletePhotoShownIsRefused() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1])
        let photo = try #require(listing.content.photos.first)

        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.deletePhoto(photo, key: .sample("write-2"))
        }

        #expect(await fixture.removals().isEmpty)
        #expect(await fixture.host.files.count == 2)
    }

    @Test("The photos an edit drops come off the host once the area takes the new version, not before")
    func editRemovesDroppedPhotosOnceAccepted() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        var content = listing.content
        let dropped = try #require(content.photos.removeLast().url)
        await fixture.area.setError(.unavailable, for: .publish)

        await #expect(throws: ListingsError.networkUnavailable) {
            try await fixture.service.update(
                listing.id, in: listing.categoryID, to: content, baseRevision: listing.revision, key: .sample("write-2")
            )
        }
        #expect(await fixture.removals().isEmpty)

        await fixture.area.setError(nil, for: .publish)
        _ = try await fixture.service.update(
            listing.id, in: listing.categoryID, to: content, baseRevision: listing.revision, key: .sample("write-3")
        )

        #expect(await fixture.host.removed.map(\.url) == [dropped])
        #expect(await fixture.host.files.count == 2)
    }

    @Test("While the area holds an edit for review, the photos it drops stay on the host: the old version shows them")
    func heldEditKeepsDroppedPhotos() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        var content = listing.content
        let dropped = content.photos.removeLast()
        let droppedURL = try #require(dropped.url)
        await fixture.area.setHoldsForReview(true)

        let edited = try await fixture.edited(listing, to: content, key: "write-2")

        #expect(edited.state == .inReview)
        #expect(await fixture.servedPhotos(of: listing).contains(dropped.id))
        #expect(await fixture.host.removed.isEmpty)
        #expect(await fixture.host.files[droppedURL] != nil)
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.deletePhoto(dropped, key: .sample("write-3"))
        }
        #expect(await fixture.removals().isEmpty)
    }

    @Test("The photos a held edit dropped come off the host once the area takes a version without them")
    func heldEditsPhotosGoOnceAVersionIsTaken() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        var content = listing.content
        let dropped = try #require(content.photos.removeLast().url)
        await fixture.area.setHoldsForReview(true)
        let held = try await fixture.edited(listing, to: content, key: "write-2")
        await fixture.area.setHoldsForReview(false)
        content.title = "Road bicycle, serviced"

        _ = try await fixture.edited(held, to: content, key: "write-3")

        #expect(await fixture.servedPhotos(of: listing) == content.photos.map(\.id))
        #expect(await fixture.host.removed.map(\.url) == [dropped])
        #expect(await fixture.host.files.count == 2)
    }

    @Test("Deleting a listing whose edit the area held takes down the photos of both versions, served or not")
    func deleteTakesDownWhatAHeldEditDropped() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        var content = listing.content
        content.photos.removeLast()
        await fixture.area.setHoldsForReview(true)
        _ = try await fixture.edited(listing, to: content, key: "write-2")
        // Once the post's lifetime is over the area serves no version, so only the journal knows the dropped photo.
        fixture.clock.advance(by: AreaListingService.Policy.standard.lifetime)
        try #require(await fixture.servedPhotos(of: listing).isEmpty)

        try await fixture.service.delete(listing.id, key: .sample("write-3"))

        #expect(await fixture.host.files.isEmpty)
    }

    @Test("The photos an edit of a rejected listing drops stay on the host while the area still serves it")
    func rejectedEditKeepsDroppedPhotos() async throws {
        let rejection = ModerationDecision(outcome: .rejected, decisionDate: Samples.now)
        let fixture = AreaPhotoFixture(moderation: { ids in ids.reduce(into: [:]) { $0[$1] = rejection } })
        let listing = try await fixture.posted(photos: [1, 2])
        var content = listing.content
        let dropped = content.photos.removeLast()

        let edited = try await fixture.edited(listing, to: content, key: "write-2")

        #expect(edited.content.photos.map(\.id) == content.photos.map(\.id))
        #expect(await fixture.servedPhotos(of: listing).contains(dropped.id))
        #expect(await fixture.host.removed.isEmpty)
    }

    @Test("The photos an edit of a paused listing drops come off the host at once: the area serves no version of it")
    func pausedEditTakesDownDroppedPhotos() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        var content = listing.content
        let dropped = try #require(content.photos.removeLast().url)
        let paused = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))

        _ = try await fixture.edited(paused, to: content, key: "write-3")

        #expect(await fixture.host.removed.map(\.url) == [dropped])
    }

    @Test("A photo's copy is kept, and taken down, whatever its identifiers' length, under a name a disk takes")
    func longIdentifiersAreKept() async throws {
        let fixture = AreaPhotoFixture(store: ShortNameFileStore())
        // Each 64 characters, as an app that names things by a SHA-256 in hex does.
        let photoID = String(repeating: "5e", count: 32)
        let uploadKey = String(repeating: "a7", count: 32)
        let photo = try await fixture.service.upload(
            Listing.Photo.Upload(
                id: .sample(photoID),
                data: PhotoSamples.cameraPhoto(width: 320, height: 240),
                contentType: "image/jpeg"
            ),
            key: .sample(uploadKey)
        )

        try await fixture.service.deletePhoto(photo, key: .sample("write-1"))

        #expect(await fixture.host.files.isEmpty)
    }

    @Test("A photo another of the owner's listings shows, or a file another photo shares, stays on the host")
    func sharedPhotosStay() async throws {
        let fixture = AreaPhotoFixture()
        let bicycles = AreaListingFixture.bicycles.id
        let first = try await fixture.uploaded(1)
        let sameBytes = try await fixture.service.upload(AreaPhotoFixture.upload(1, as: 9), key: .sample("upload-9"))
        var content = AreaListingFixture.content()
        content.photos = [first]
        let one = try await fixture.service.create(in: bicycles, content, key: .sample("write-1"))
        let two = try await fixture.service.create(in: bicycles, content, key: .sample("write-2"))

        try await fixture.service.delete(one.id, key: .sample("write-3"))
        #expect(await fixture.removals().isEmpty)

        try await fixture.service.delete(two.id, key: .sample("write-4"))
        #expect(sameBytes.url == first.url)
        #expect(await fixture.removals().isEmpty)
        #expect(await fixture.host.files.count == 2)

        try await fixture.service.deletePhoto(sameBytes, key: .sample("write-5"))
        #expect(await fixture.host.files.isEmpty)
    }
}

// MARK: - Versions with one date

extension AreaListingServicePhotoTests {
    @Test("An edit made in the second of the version it changes leaves on the host every photo the area serves")
    func editInTheSameSecondKeepsTheServedPhotos() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        var content = listing.content
        content.photos.removeLast()

        // No time passes, unlike `edited(_:to:key:)`, so the area holds two versions with one date.
        _ = try await fixture.service.update(
            listing.id, in: listing.categoryID, to: content, baseRevision: listing.revision, key: .sample("write-2")
        )

        let served = await fixture.area.posts
            .filter { post in post.address?.rawValue == listing.id.rawValue }
            .flatMap { post in post.body.content.photos.flatMap { [$0.url, $0.thumbnailURL].compactMap(\.self) } }
        let files = await fixture.host.files
        try #require(!served.isEmpty)
        withKnownIssue("Of two versions with one date the area keeps the lower ID, yet answers the other as posted") {
            #expect(served.filter { files[$0] == nil }.isEmpty, "the area serves photos the host no longer has")
        }
    }
}
