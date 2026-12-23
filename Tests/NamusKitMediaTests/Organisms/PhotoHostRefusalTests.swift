import Foundation
import Testing
@testable import NamusKitMedia

/// Every ``PhotoHost`` makes the seam's one check first, ``PhotoHost/checkPublishable(_:)``, so a photo that still
/// says where it was taken, or anything else about its camera, never reaches a host's work. The photos are prepared
/// by ``PhotoProcessor`` from one that carries a place, a camera and a caption, so the tests sit with the organisms.
@Suite("A photo host refuses a photo that keeps metadata", .timeLimit(.minutes(1)))
struct PhotoHostRefusalTests {
    let processor = PhotoProcessor()

    @Test("A photo that keeps its camera data or its place is refused before the host records it", arguments: [
        MetadataPolicy.removeLocation, .keepAll
    ])
    func refusesKeptMetadata(policy: MetadataPolicy) async throws {
        let photo = try await prepared(keeping: policy)
        let host = RecordingHost()
        await #expect(throws: MediaError.metadataNotRemoved) { try await host.publish(photo) }
        #expect(await host.published.isEmpty)
    }

    @Test("A photo with every piece of metadata removed passes the check")
    func passesRemoveAll() async throws {
        let photo = try await prepared(keeping: .removeAll)
        let host = RecordingHost()
        let hosted = try await host.publish(photo)
        #expect(await host.published == [photo])
        #expect(hosted.contentHash == ContentHash(of: photo.image.data))
    }

    /// A small photo carrying a place, a camera and a caption, prepared with `policy`.
    func prepared(keeping policy: MetadataPolicy) async throws -> PreparedPhoto {
        let source = Fixtures.encoded(width: 120, height: 90, properties: Fixtures.cameraMetadata)
        return try await processor.prepare(.data(source), settings: PhotoSettings(metadata: policy))
    }
}

/// A host written as every host is: the seam's check first, then its work, which here only records what it was given.
private actor RecordingHost: PhotoHost {
    private(set) var published: [PreparedPhoto] = []

    func publish(_ photo: PreparedPhoto) async throws(MediaError) -> HostedPhoto {
        try checkPublishable(photo)
        published.append(photo)
        return HostedPhoto(
            url: URL(filePath: "/hosted/photo.jpg"),
            contentHash: ContentHash(of: photo.image.data),
            pixelSize: photo.image.pixelSize,
            mimeType: photo.image.format.mimeType,
            byteCount: photo.image.data.count
        )
    }

    func remove(_ photo: HostedPhoto) async throws(MediaError) {}
}
