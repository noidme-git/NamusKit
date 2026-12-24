import CoreGraphics
import Foundation
import ImageIO
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitMedia
import NamusKitPlaces
import Testing
import UniformTypeIdentifiers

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
}

// MARK: - The fixture

/// The seller's ``AreaListingService`` over listings kept in memory as area posts, with a photo host, a journal and
/// a clock in memory.
struct AreaPhotoFixture {
    let clock = ManualClock(startDate: Samples.now)
    let area: InMemoryAreaPostService<Listing>
    let store = InMemoryFileStore()
    let host = InMemoryPhotoHost()
    let service: AreaListingService

    /// A fixture whose service reads and keeps listings by `policy` and writes to `log`.
    init(policy: AreaListingService.Policy = .standard, log: Log = .disabled) {
        let clock = clock
        area = InMemoryAreaPostService(author: Samples.seller, posts: [], pageSize: 100) { clock.date }
        service = AreaListingService(
            owner: Samples.seller,
            area: area,
            categories: AreaListingFixture.tree,
            indexing: AreaListingFixture.indexing,
            photos: host,
            store: store,
            policy: policy,
            now: { clock.date },
            log: log
        )
    }

    /// A second service for the seller on the same area, host and journal, as after a relaunch.
    func relaunched() -> AreaListingService {
        let clock = clock
        return AreaListingService(
            owner: Samples.seller,
            area: area,
            categories: AreaListingFixture.tree,
            indexing: AreaListingFixture.indexing,
            photos: host,
            store: store,
            now: { clock.date }
        )
    }

    /// The photos the host was asked to publish, in order.
    func published() async -> [PreparedPhoto] {
        await host.requests.compactMap { request in
            guard case .publish(let photo) = request else { return nil }
            return photo
        }
    }

    /// The photos the host was asked to take down, in order, whether it did or not.
    func removals() async -> [HostedPhoto] {
        await host.requests.compactMap { request in
            guard case .remove(let photo) = request else { return nil }
            return photo
        }
    }
}

// MARK: - Photos made in the test

/// Photos as a phone's camera writes them, made in the test so nothing is read from the bundle or the network.
enum PhotoSamples {
    /// A JPEG of `width` by `height` that says where it was taken and with what: a gradient under deterministic noise,
    /// which compresses about as badly as a photo does.
    static func cameraPhoto(width: Int = 2_000, height: Int = 1_500, seed: UInt32 = 1) -> Data {
        let data = NSMutableData()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let pixels = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4)
        else {
            preconditionFailure("A bitmap of a sample's size can always be made.")
        }
        var state = seed
        for row in 0..<height {
            for column in 0..<width {
                state = state &* 1_664_525 &+ 1_013_904_223
                let noise = UInt8(truncatingIfNeeded: state >> 24) / 3
                let offset = (row * width + column) * 4
                pixels[offset] = UInt8(column * 170 / max(1, width - 1)) &+ noise
                pixels[offset + 1] = UInt8(row * 170 / max(1, height - 1)) &+ noise
                pixels[offset + 2] = 120 &+ noise
                pixels[offset + 3] = 255
            }
        }
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else {
            preconditionFailure("A sample's bitmap can always be written as a JPEG.")
        }
        let place: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 12.97,
            kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 77.59,
            kCGImagePropertyGPSLongitudeRef: "E"
        ]
        let camera: [CFString: Any] = [kCGImagePropertyTIFFMake: "ExampleCamera"]
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: place,
            kCGImagePropertyTIFFDictionary: camera,
            kCGImageDestinationLossyCompressionQuality: 0.9
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            preconditionFailure("A sample's JPEG can always be finished.")
        }
        return data as Data
    }

    /// Whether the image in `data` says where it was taken.
    static func hasPlace(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return false }
        return properties[kCGImagePropertyGPSDictionary] != nil
    }
}
