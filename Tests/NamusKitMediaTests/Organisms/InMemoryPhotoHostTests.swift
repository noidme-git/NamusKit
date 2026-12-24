import Foundation
import Testing
@testable import NamusKitMedia

/// ``InMemoryPhotoHost`` keeps what it publishes by the SHA-256 of its bytes, as a host that addresses files by their
/// content does, records every call that reaches it, and fails as a test sets it to. The photos are built here from a
/// few bytes, as the host never decodes them, and their hashes are written out as `shasum -a 256` gives them.
@Suite("An in-memory photo host", .timeLimit(.minutes(1)))
struct InMemoryPhotoHostTests {
    /// The SHA-256 of "a photo".
    static let photoHash = "d4e24d749a4fe2f161af2de913c0402b04e3ae287dafd0f9dbfa4a5c56c69285"
    /// The SHA-256 of "its thumbnail".
    static let thumbnailHash = "5ee44c412946f753f9487a33d053dd8f6fcb588ba706f831ddf3a0fb1264e694"
    /// The SHA-256 of "another photo".
    static let otherHash = "c33f56295a68c5740ad0abce4f508201d19f583a7c1d41a2fe9dbdf39e689592"

    let photo = Self.prepared("a photo", thumbnail: "its thumbnail")
    let other = Self.prepared("another photo")

    @Test("The same photo published twice is kept once, at the one address its hash names")
    func inMemoryPublishesByHash() async throws {
        let host = InMemoryPhotoHost()

        let first = try await host.publish(photo)
        let again = try await host.publish(photo)
        let second = try await host.publish(other)

        let url = try #require(URL(string: "https://photos.invalid/\(Self.photoHash).jpeg"))
        let thumbnailURL = try #require(URL(string: "https://photos.invalid/\(Self.thumbnailHash).jpeg"))
        let otherURL = try #require(URL(string: "https://photos.invalid/\(Self.otherHash).jpeg"))
        #expect(first == HostedPhoto(
            url: url,
            thumbnailURL: thumbnailURL,
            contentHash: try ContentHash(hexEncoded: Self.photoHash),
            thumbnailHash: try ContentHash(hexEncoded: Self.thumbnailHash),
            pixelSize: PixelSize(width: 1600, height: 1200),
            mimeType: "image/jpeg",
            byteCount: 7
        ))
        #expect(again == first)
        #expect(second.url == otherURL)
        #expect(second.thumbnailURL == nil)
        #expect(second.thumbnailHash == nil)
        #expect(await host.files == [
            url: Data("a photo".utf8),
            thumbnailURL: Data("its thumbnail".utf8),
            otherURL: Data("another photo".utf8)
        ])
        #expect(await host.requests == [.publish(photo), .publish(photo), .publish(other)])
    }

    @Test("A photo taken down is forgotten with its thumbnail, and the others stay")
    func removeForgets() async throws {
        let host = InMemoryPhotoHost()
        let hosted = try await host.publish(photo)
        let kept = try await host.publish(other)

        try await host.remove(hosted)

        #expect(await host.files == [kept.url: Data("another photo".utf8)])
        #expect(await host.removed == [hosted])
        #expect(await host.requests == [.publish(photo), .publish(other), .remove(hosted)])
        #expect(try await host.publish(photo) == hosted)
    }

    @Test("A photo it no longer keeps is taken down again without a failure, and isn't counted twice")
    func removeAgainSucceeds() async throws {
        let host = InMemoryPhotoHost()
        let hosted = try await host.publish(photo)

        try await host.remove(hosted)
        try await host.remove(hosted)

        #expect(await host.files.isEmpty)
        #expect(await host.removed == [hosted])
        #expect(await host.requests == [.publish(photo), .remove(hosted), .remove(hosted)])
    }

    @Test("Every call fails with the error set, after it's recorded, keeping and removing nothing, until it's cleared")
    func errorsAsSet() async throws {
        let host = InMemoryPhotoHost()
        let hosted = try await host.publish(photo)

        await host.setError(.rateLimited(retryAfter: .seconds(30)))
        await #expect(throws: MediaError.rateLimited(retryAfter: .seconds(30))) { try await host.publish(other) }
        await #expect(throws: MediaError.rateLimited(retryAfter: .seconds(30))) { try await host.remove(hosted) }
        #expect(Set(await host.files.keys) == [hosted.url, try #require(hosted.thumbnailURL)])
        #expect(await host.removed.isEmpty)

        await host.setError(nil)
        try await host.remove(hosted)
        #expect(await host.files.isEmpty)
        #expect(await host.requests == [.publish(photo), .publish(other), .remove(hosted), .remove(hosted)])
    }

    /// A photo of `bytes`, prepared with every piece of metadata removed, with a thumbnail of `thumbnail` when given.
    static func prepared(_ bytes: String, thumbnail: String? = nil) -> PreparedPhoto {
        PreparedPhoto(
            image: EncodedImage(data: Data(bytes.utf8), format: .jpeg, pixelSize: PixelSize(width: 1600, height: 1200)),
            thumbnail: thumbnail.map { bytes in
                EncodedImage(data: Data(bytes.utf8), format: .jpeg, pixelSize: PixelSize(width: 400, height: 300))
            },
            metadata: .removeAll
        )
    }
}
