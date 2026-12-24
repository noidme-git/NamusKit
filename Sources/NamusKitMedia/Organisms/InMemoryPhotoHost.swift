import Foundation
import UniformTypeIdentifiers

/// A photo host that keeps photos in memory, for tests and previews: it publishes as a host that addresses files by
/// their content does, records every call that reaches it, and fails as a test sets it to.
///
/// ```swift
/// @Test func aPublishedPhotoKeepsNoPlace() async throws {
///     let host = InMemoryPhotoHost()
///     let photo = try await PhotoProcessor().prepare(.data(pickedPhoto), settings: .standard)
///     let hosted = try await host.publish(photo)
///     #expect(await host.files[hosted.url] == photo.image.data)
/// }
/// ```
///
/// It behaves like this:
///
/// - **Checked first.** It makes the seam's check, ``PhotoHost/checkPublishable(_:)``, before anything else, so a
///   photo that keeps metadata is ``MediaError/metadataNotRemoved`` and never reaches it.
/// - **By content.** It keeps the photo and its thumbnail each at `https://photos.invalid/<hash>.<extension>`: the
///   SHA-256 of its bytes in hex and its format's file extension, under a name reserved never to resolve. The same
///   photo published again is kept once, at the same address.
/// - **Taking down.** Removing a photo forgets it and its thumbnail. Removing one it no longer keeps succeeds and
///   changes nothing, so a takedown can be tried again.
/// - **Failures.** After ``setError(_:)``, every call is recorded and then fails with that error, keeping and removing
///   nothing, until the error is cleared.
///
/// As a stand-in for tests and previews it never logs.
public actor InMemoryPhotoHost: PhotoHost {
    /// A call that reached the host.
    public enum Request: Sendable, Hashable {
        /// ``InMemoryPhotoHost/publish(_:)`` with this photo.
        case publish(PreparedPhoto)
        /// ``InMemoryPhotoHost/remove(_:)`` with this photo.
        case remove(HostedPhoto)
    }

    /// Every call that reached it, in order, each recorded before it fails. A photo the seam's check refuses never
    /// reaches it, so isn't here.
    public private(set) var requests: [Request] = []
    /// The files it keeps, photos and thumbnails, by the address each can be fetched at.
    public private(set) var files: [URL: Data] = [:]
    /// The photos it took down while it kept them, in order.
    public private(set) var removed: [HostedPhoto] = []

    private var error: MediaError?

    /// A host that keeps nothing yet and fails no call.
    public init() {}

    /// Makes every call fail with `error` from now on, after it's recorded, or work again when `error` is nil.
    public func setError(_ error: MediaError?) {
        self.error = error
    }

    /// Keeps `photo` and its thumbnail by the SHA-256 of their bytes, and says where.
    ///
    /// - Throws: ``MediaError/metadataNotRemoved`` for a photo that keeps metadata, before it's recorded, and the
    ///   error ``setError(_:)`` set, after it's recorded.
    public func publish(_ photo: PreparedPhoto) async throws(MediaError) -> HostedPhoto {
        try checkPublishable(photo)
        try arrive(.publish(photo))
        let kept = keep(photo.image)
        let keptThumbnail = photo.thumbnail.map(keep)
        return HostedPhoto(
            url: kept.url,
            thumbnailURL: keptThumbnail?.url,
            contentHash: kept.hash,
            thumbnailHash: keptThumbnail?.hash,
            pixelSize: photo.image.pixelSize,
            mimeType: photo.image.format.mimeType,
            byteCount: photo.image.data.count
        )
    }

    /// Forgets `photo` and its thumbnail, or changes nothing when it no longer keeps them.
    ///
    /// - Throws: The error ``setError(_:)`` set, after it's recorded.
    public func remove(_ photo: HostedPhoto) async throws(MediaError) {
        try arrive(.remove(photo))
        let wasKept = files.removeValue(forKey: photo.url) != nil
        if let thumbnailURL = photo.thumbnailURL {
            files.removeValue(forKey: thumbnailURL)
        }
        if wasKept {
            removed.append(photo)
        }
    }

    /// Records `request`, then throws the error set.
    private func arrive(_ request: Request) throws(MediaError) {
        requests.append(request)
        if let error {
            throw error
        }
    }

    /// Keeps `image`'s bytes at the address their SHA-256 names, and gives the address and the hash.
    private func keep(_ image: EncodedImage) -> (url: URL, hash: ContentHash) {
        let hash = ContentHash(of: image.data)
        guard let fileExtension = image.format.contentType.preferredFilenameExtension,
              let url = URL(string: "https://photos.invalid/\(hash.hexEncodedString()).\(fileExtension)")
        else {
            preconditionFailure("Every image format has a file extension, and a hex name always makes an address")
        }
        files[url] = image.data
        return (url, hash)
    }
}
