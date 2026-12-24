import Foundation
import Testing
@testable import NamusKitMedia

/// Every ``PhotoHost`` makes the seam's one check first, ``PhotoHost/checkPublishable(_:)``, so a photo that still
/// says where it was taken, or anything else about its camera, never reaches a host's work: here
/// ``InMemoryPhotoHost``'s, which records every call that reaches it. The photos are prepared by ``PhotoProcessor``
/// from one that carries a place, a camera and a caption, so the tests sit with the organisms.
@Suite("A photo host refuses a photo that keeps metadata", .timeLimit(.minutes(1)))
struct PhotoHostRefusalTests {
    let processor = PhotoProcessor()

    @Test("A photo that keeps its camera data or its place is refused before the host records it", arguments: [
        MetadataPolicy.removeLocation, .keepAll
    ])
    func refusesKeptMetadata(policy: MetadataPolicy) async throws {
        let photo = try await prepared(keeping: policy)
        let host = InMemoryPhotoHost()
        await #expect(throws: MediaError.metadataNotRemoved) { try await host.publish(photo) }
        #expect(await host.requests.isEmpty)
        #expect(await host.files.isEmpty)
    }

    @Test("A photo with every piece of metadata removed passes the check")
    func passesRemoveAll() async throws {
        let photo = try await prepared(keeping: .removeAll)
        let host = InMemoryPhotoHost()
        let hosted = try await host.publish(photo)
        #expect(await host.requests == [.publish(photo)])
        #expect(await host.files[hosted.url] == photo.image.data)
        #expect(hosted.contentHash == ContentHash(of: photo.image.data))
    }

    /// A small photo carrying a place, a camera and a caption, prepared with `policy`.
    func prepared(keeping policy: MetadataPolicy) async throws -> PreparedPhoto {
        let source = Fixtures.encoded(width: 120, height: 90, properties: Fixtures.cameraMetadata)
        return try await processor.prepare(.data(source), settings: PhotoSettings(metadata: policy))
    }
}
