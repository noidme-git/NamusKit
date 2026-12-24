import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitMedia
import Testing

// MARK: - The photos of listings as area posts

extension LogCoverageTests {
    @Test("A marketplace of area posts logs its photos by sizes, counts and cases, never an address or a hash")
    func areaPhotos() async throws {
        let fixture = AreaPhotoFixture(log: log)
        let service = fixture.service
        let first = try await fixture.uploaded(1)
        let second = try await fixture.uploaded(2)
        var content = Personal.content
        content.photos = [first, second]
        let listing = try await service.create(in: Samples.bicycles, content, key: .sample("write-1"))
        content.photos = [first]
        fixture.clock.advance(by: .seconds(1))
        _ = try await service.update(
            listing.id, in: Samples.bicycles, to: content, baseRevision: listing.revision, key: .sample("write-2")
        )
        await #expect(throws: ListingsError.notAllowed) {
            try await service.deletePhoto(first, key: .sample("write-3"))
        }
        let third = try await fixture.uploaded(3)
        await fixture.host.setError(.hostUnavailable)
        await #expect(throws: ListingsError.networkUnavailable) {
            try await service.deletePhoto(third, key: .sample("write-4"))
        }
        await fixture.host.setError(nil)
        await fixture.area.setHoldsForReview(true)
        content.photos = []
        fixture.clock.advance(by: .seconds(1))
        _ = try await service.update(
            listing.id, in: Samples.bicycles, to: content, baseRevision: listing.revision, key: .sample("write-5")
        )
        fixture.clock.advance(by: .seconds(60))
        try await service.delete(listing.id, key: .sample("write-6"))
        let notAPhoto = Listing.Photo.Upload(id: .sample("photo-4"), data: Data([1, 2, 3]), contentType: "image/jpeg")
        await #expect(throws: ListingsError.self) { try await service.upload(notAPhoto, key: .sample("upload-4")) }

        let category = "listings.area"
        let uploaded = try #require(await fixture.published().first)
        expectEntry(.info, "media.photos", "Prepared a photo of \(uploaded.image.pixelSize)")
        expectEntry(.info, category, "Uploaded the photo \(token(first.id)): \(uploaded.image.data.count) bytes")
        expectEntry(.debug, category, "Took down 1 photos; 0 wait in the journal")
        expectEntry(.warning, category, "Didn't delete the photo \(token(first.id)), which a listing kept here shows")
        expectEntry(.warning, category, "Couldn't take down the photo \(token(third.id)), which waits: ")
        expectEntry(.debug, category, "Took down 0 photos; 1 wait in the journal")
        expectEntry(.debug, category, "Kept 1 photos on the host, which an older version the area may serve shows")
        expectEntry(.debug, category, "Took down 2 photos; 0 wait in the journal")
        expectEntry(.warning, category, "Couldn't upload the photo \(token(notAPhoto.id)): MediaError.unreadable")
        expectNothingPersonal()
        let hashes = await fixture.published().map { photo in ContentHash(of: photo.image.data).hexEncodedString() }
        for entry in sink.entries {
            #expect(entry.message.contains("photo-") == false, "\(entry.message)")
            for hash in hashes {
                #expect(entry.message.contains(hash) == false, "\(entry.message)")
            }
        }
    }

    @Test("A takedown the host refuses logs each wait, and an error once it's given up, by redacted identifier")
    func areaPhotoTakedowns() async throws {
        let host = InMemoryPhotoHost()
        let scripted = ScriptedTakedownHost(base: host)
        await scripted.refuseTakedowns(with: .hostRefused)
        let fixture = AreaPhotoFixture(host: host, photos: scripted, log: log)
        let photo = try await fixture.uploaded(1)
        for number in 1...5 {
            await #expect(throws: ListingsError.notAllowed) {
                try await fixture.service.deletePhoto(photo, key: .sample("write-\(number)"))
            }
        }

        let category = "listings.area"
        let refused = "Couldn't take down the photo \(token(photo.id)), which waits: MediaError.hostRefused"
        expectEntry(.warning, category, refused)
        let givenUp = "Gave up taking down the photo \(token(photo.id)), which the host refused 5 times"
        expectEntry(.error, category, givenUp)
        expectEntry(.debug, category, "Took down 0 photos; 0 wait in the journal")
        expectNothingPersonal()
    }

    @Test("An upload that waits for a takedown of its file logs the wait by redacted identifier")
    func areaPhotoWaits() async throws {
        let host = InMemoryPhotoHost()
        let scripted = ScriptedTakedownHost(base: host)
        let fixture = AreaPhotoFixture(host: host, photos: scripted, log: log)
        let service = fixture.service
        let photo = try await fixture.uploaded(1)
        await scripted.holdTakedowns()
        async let deleted: Void = service.deletePhoto(photo, key: .sample("write-1"))
        #expect(await eventually { await scripted.takedownCount == 1 })
        let again = AreaPhotoFixture.upload(1, as: 9)
        async let copy = service.upload(again, key: .sample("upload-9"))
        let wait = "Waits for another call to be done with the file of the photo \(token(again.id))"
        #expect(await sink.waitForEntry { entry in entry.message == wait } != nil)
        await scripted.releaseTakedowns()
        try await deleted
        _ = try await copy

        expectEntry(.debug, "listings.area", wait)
        expectNothingPersonal()
    }
}
