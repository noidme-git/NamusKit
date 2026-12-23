import Foundation
import Testing
@testable import NamusKitMedia

/// A prepared photo says which metadata it kept, so a ``PhotoHost`` can tell a photo stripped of everything from one
/// that still says where it was taken. The tests prepare photos with ``PhotoProcessor``, so they sit with the
/// organisms.
@Suite("Prepared photos record how they were prepared", .timeLimit(.minutes(1)))
struct PreparedPhotoTests {
    let processor = PhotoProcessor()

    @Test("A prepared photo records the metadata policy its settings gave", arguments: [
        MetadataPolicy.removeAll, .removeLocation, .keepAll
    ])
    func recordsTheSettingsPolicy(policy: MetadataPolicy) async throws {
        let source = Fixtures.encoded(width: 200, height: 150, properties: Fixtures.cameraMetadata)
        let photo = try await processor.prepare(.data(source), settings: PhotoSettings(metadata: policy))
        #expect(photo.metadata == policy)
    }

    @Test("The default settings record that every piece of metadata was removed")
    func defaultSettingsRecordRemoveAll() async throws {
        let source = Fixtures.encoded(width: 200, height: 150, properties: Fixtures.cameraMetadata)
        let photo = try await processor.prepare(.data(source))
        #expect(photo.metadata == .removeAll)
    }
}
