import Foundation
import NamusKitCore
import NamusKitMedia

// Photos: prepared here, published to the photo host, kept in the journal, and taken down once nothing shows them.
extension AreaListingService {
    /// Prepares the photo with ``Policy/photoSettings``, publishes it and its thumbnail to the photo host, and keeps
    /// the copy in the journal. The host gets only what the service prepared: whatever the bytes held, it publishes
    /// them upright, downscaled, re-encoded and stripped of all metadata, location included. The same upload sent
    /// again, even after a relaunch, gets its first answer and publishes nothing more.
    ///
    /// - Returns: The photo with where the host keeps it and its thumbnail.
    /// - Throws: ``ListingsError/unsupported`` with no photo host; ``ListingsError/invalid(_:)`` on the photos for
    ///   bytes that aren't a photo, or one too large to decode, to prepare within the settings' size or for the host
    ///   to keep; ``ListingsError/notAllowed`` when the host refuses it, as it does a photo the settings let keep any
    ///   metadata; and the host's waits and sign-ins as the kit's.
    public func upload(
        _ photo: Listing.Photo.Upload,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing.Photo {
        guard let photos else { throw .unsupported }
        if let kept = keptPhoto(photo.id, uploadedBy: key), !kept.isWaitingForRemoval {
            return kept.answer
        }
        let change = Change(key: key, wipes: wipeCount)
        let hosted = try await hosting(photo.id) { () async throws(MediaError) in
            let prepared = try await processor.prepare(.data(photo.data), settings: policy.photoSettings)
            return try await photos.publish(prepared)
        }
        let entry = PhotoEntry(write: key, photo: photo.id, hosted: hosted, isWaitingForRemoval: false)
        keep(entry, for: change)
        log.info("Uploaded the photo \(redacted: photo.id): \(hosted.byteCount) bytes, \(public: hosted.pixelSize)")
        return entry.answer
    }

    // MARK: Errors

    /// What `work` gives, its media error mapped onto the kit's and logged by its case.
    private func hosting<Value>(
        _ id: Listing.Photo.ID,
        _ work: () async throws(MediaError) -> Value
    ) async throws(ListingsError) -> Value {
        do {
            return try await work()
        } catch {
            log.warning("Couldn't upload the photo \(redacted: id): \(error)")
            throw Self.error(error)
        }
    }

    /// The kit's error for the media one: what couldn't be prepared is a problem with the photos, and what the host
    /// refused or couldn't do is said as a marketplace would.
    static func error(_ error: MediaError) -> ListingsError {
        switch error {
        case .unreadable:
            .invalid([ListingProblem(.photos, .rejected(code: "unreadable", message: nil))])
        case .exceedsDecodingLimits, .exceedsByteLimit, .tooLarge:
            .invalid([ListingProblem(.photos, .rejected(code: "too-large", message: nil))])
        case .hostRefused, .metadataNotRemoved: .notAllowed
        case .hostUnavailable: .networkUnavailable
        case .rateLimited(let retryAfter): .rateLimited(retryAfter: retryAfter)
        case .unauthorized: .unauthorized
        case .unsupportedFormat, .encodingFailed, .malformedData, .unsupportedVersion, .chunkOutOfRange,
             .chunkMismatch, .contentMismatch, .incomplete, .fileAccessFailed, .cancelled:
            .unexpected
        }
    }
}

// MARK: The photo journal

extension AreaListingService {
    /// A copy of a photo uploaded on this device, kept until the host takes it down.
    struct PhotoEntry: Sendable, Hashable {
        /// The key of the upload that published it.
        var write: ListingWrite.ID
        /// The photo it's a copy of.
        var photo: Listing.Photo.ID
        /// Where the host keeps it, and what it needs to take it down.
        var hosted: HostedPhoto
        /// Whether nothing shows it any more, so it waits for the host to take it down.
        var isWaitingForRemoval: Bool

        /// The photo as its upload answered: its identifier and where the host keeps it and its thumbnail.
        var answer: Listing.Photo {
            Listing.Photo(id: photo, url: hosted.url, thumbnailURL: hosted.thumbnailURL)
        }

        /// The name of its file: the upload's key and the photo's identifier, `<write>/<photo>`, each in hex.
        var name: String {
            Self.name(write: write, photo: photo)
        }

        /// The name of the file of the copy the upload `write` made of the photo `photo`.
        static func name(write: ListingWrite.ID, photo: Listing.Photo.ID) -> String {
            "\(ListingFiles.name(for: write))-\(ListingFiles.name(for: photo))"
        }
    }

    /// The journal's copy of the photo `id` that the upload `write` made; nil when there's none or it can't be read,
    /// which is logged.
    func keptPhoto(_ id: Listing.Photo.ID, uploadedBy write: ListingWrite.ID) -> PhotoEntry? {
        do {
            return try journal.photoEntry(named: PhotoEntry.name(write: write, photo: id))
        } catch {
            log.error("Couldn't read the photos in the journal: \(error)")
            return nil
        }
    }

    /// Keeps `entry` in the journal as `change` left it, logging a failure. A change a data wipe came after keeps
    /// nothing.
    func keep(_ entry: PhotoEntry, for change: Change) {
        guard change.wipes == wipeCount else {
            log.debug("An upload answered after a data wipe: kept nothing")
            return
        }
        do {
            try journal.save(entry)
        } catch {
            log.error("Couldn't keep the photo \(redacted: entry.photo) in the journal: \(error)")
        }
    }
}

extension AreaListingService.Journal {
    /// The entry the photo file `name` holds; nil for none, a newer version or one that can't be read, which is
    /// removed.
    func photoEntry(named name: String) throws -> AreaListingService.PhotoEntry? {
        let path = photoPath(of: name)
        guard let bytes = try store.load(path) else { return nil }
        switch ListingFiles.decode(AreaListingService.PhotoEntry.self, from: bytes) {
        case .value(let entry):
            return entry
        case .newer:
            return nil
        case .malformed:
            try store.remove(path)
            return nil
        }
    }

    /// Keeps `entry`, replacing what its file held.
    func save(_ entry: AreaListingService.PhotoEntry) throws {
        try store.save(ListingFiles.encode(entry), to: photoPath(of: entry.name))
    }

    /// The path of the photo file `name`, in the directory's "photos" folder beside the listings'.
    private func photoPath(of name: String) -> String {
        "\(directory)/photos/\(name)"
    }
}

// MARK: Coding

extension AreaListingService.PhotoEntry: Codable {
    private enum CodingKeys: String, CodingKey {
        case write, photo, url, thumbnailURL, contentHash, thumbnailHash, width, height, mimeType, byteCount
        case isWaitingForRemoval
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        write = try container.decode(ListingWrite.ID.self, forKey: .write)
        photo = try container.decode(Listing.Photo.ID.self, forKey: .photo)
        hosted = try HostedPhoto(
            url: container.decode(URL.self, forKey: .url),
            thumbnailURL: container.decodeIfPresent(URL.self, forKey: .thumbnailURL),
            contentHash: ContentHash(hexEncoded: container.decode(String.self, forKey: .contentHash)),
            thumbnailHash: container.decodeIfPresent(String.self, forKey: .thumbnailHash).map { text in
                try ContentHash(hexEncoded: text)
            },
            pixelSize: PixelSize(
                width: container.decode(Int.self, forKey: .width),
                height: container.decode(Int.self, forKey: .height)
            ),
            mimeType: container.decode(String.self, forKey: .mimeType),
            byteCount: container.decode(Int.self, forKey: .byteCount)
        )
        isWaitingForRemoval = try container.decode(Bool.self, forKey: .isWaitingForRemoval)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(write, forKey: .write)
        try container.encode(photo, forKey: .photo)
        try container.encode(hosted.url, forKey: .url)
        try container.encodeIfPresent(hosted.thumbnailURL, forKey: .thumbnailURL)
        try container.encode(hosted.contentHash.hexEncodedString(), forKey: .contentHash)
        try container.encodeIfPresent(hosted.thumbnailHash?.hexEncodedString(), forKey: .thumbnailHash)
        try container.encode(hosted.pixelSize.width, forKey: .width)
        try container.encode(hosted.pixelSize.height, forKey: .height)
        try container.encode(hosted.mimeType, forKey: .mimeType)
        try container.encode(hosted.byteCount, forKey: .byteCount)
        try container.encode(isWaitingForRemoval, forKey: .isWaitingForRemoval)
    }
}
