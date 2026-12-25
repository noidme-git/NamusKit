import CryptoKit
import Foundation
import NamusKitCore
import NamusKitMedia
import NamusKitWire

// Photos: prepared here, published to the photo host and kept in the journal; the takedowns take them down again.
extension AreaListingService {
    /// Prepares the photo with ``Policy/photoSettings``, publishes it and its thumbnail to the photo host, and keeps
    /// the copy in the journal. The host gets only what the service prepared: whatever the bytes held, it publishes
    /// them upright, downscaled, re-encoded and stripped of all metadata, location included. The same upload sent
    /// again, even after a relaunch, gets its first answer and publishes nothing more. A photo whose file a takedown is
    /// taking off the host waits for it, and is then published again. The copies waiting to be taken down whose next
    /// try is due go after it.
    ///
    /// - Returns: The photo with where the host keeps it and its thumbnail.
    /// - Throws: ``ListingsError/unsupported`` with no photo host; ``ListingsError/invalid(_:)`` on the photos for
    ///   bytes that aren't a photo, or one too large to decode, to prepare within the settings' size or for the host
    ///   to keep; ``ListingsError/notAllowed`` when the host refuses it, as it does a photo the settings let keep any
    ///   metadata; ``ListingsError/networkUnavailable`` when the host can't be reached or the upload is cancelled;
    ///   and the host's waits and sign-ins as the kit's.
    public func upload(
        _ photo: Listing.Photo.Upload,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing.Photo {
        guard let photos else { throw .unsupported }
        if let kept = keptPhoto(photo.id, uploadedBy: key), kept.takedown == nil {
            return kept.answer
        }
        let change = Change(key: key, wipes: wipeCount)
        let prepared = try await hosting(photo.id) { () async throws(MediaError) in
            try await processor.prepare(.data(photo.data), settings: policy.photoSettings)
        }
        let entry = try await publishPhoto(prepared, as: photo.id, key: key, to: photos, for: change)
        let hosted = entry.hosted
        log.info("Uploaded the photo \(redacted: photo.id): \(hosted.byteCount) bytes, \(public: hosted.pixelSize)")
        await takeDown()
        return entry.answer
    }

    /// Publishes `prepared`, the photo `id` as the upload `key` prepared it, to `host`, and keeps its copy as `change`
    /// left it. The file is held from before it's published until its copy is kept, so no takedown takes it off the
    /// host meanwhile. It's named by the prepared photo's SHA-256, which the host's content hash is, as a host
    /// publishes the bytes it's given.
    private func publishPhoto(
        _ prepared: PreparedPhoto,
        as id: Listing.Photo.ID,
        key: ListingWrite.ID,
        to host: any PhotoHost,
        for change: Change
    ) async throws(ListingsError) -> PhotoEntry {
        let file = ContentHash(of: prepared.image.data)
        await holdForPublishing(file, of: id)
        defer { letGoAfterPublishing(file) }
        let hosted = try await hosting(id) { () async throws(MediaError) in
            try await host.publish(prepared)
        }
        let entry = PhotoEntry(write: key, photo: id, hosted: hosted)
        keep(entry, for: change)
        return entry
    }

    /// Takes the copies of the photo uploaded here off the photo host at once, and forgets them, with the copies
    /// waiting to be taken down whose next try is due. A copy whose file another call is publishing or taking down
    /// waits for that call first. Deleting a photo with no copy here changes nothing.
    ///
    /// - Throws: ``ListingsError/unsupported`` with no photo host; ``ListingsError/notAllowed`` for a photo one of
    ///   the owner's listings kept here shows; and as the host answers, when the copy waits in the journal for its
    ///   next try, or, refused for the fifth time, is given up and stays on the host.
    public func deletePhoto(_ photo: Listing.Photo, key: ListingWrite.ID) async throws(ListingsError) {
        guard photos != nil else { throw .unsupported }
        guard !shownPhotos().contains(photo.id) else {
            log.warning("Didn't delete the photo \(redacted: photo.id), which a listing kept here shows")
            throw .notAllowed
        }
        if let error = await takeDown([photo.id])[photo.id] {
            throw Self.error(error)
        }
        log.info("Deleted the photo \(redacted: photo.id)")
    }

    /// The photos the owner's listings kept here show, in whatever state, and those the older versions of them that
    /// the area may still serve show.
    func shownPhotos() -> Set<Listing.Photo.ID> {
        Set(keptEntries().flatMap(\.photosShown))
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
    /// refused or couldn't do is said as a marketplace would. Work cancelled, as a send the outbox stopped waiting for,
    /// is the network's, so it's tried again.
    static func error(_ error: MediaError) -> ListingsError {
        switch error {
        case .unreadable:
            .invalid([ListingProblem(.photos, .rejected(code: "unreadable", message: nil))])
        case .exceedsDecodingLimits, .exceedsByteLimit, .tooLarge:
            .invalid([ListingProblem(.photos, .rejected(code: "too-large", message: nil))])
        case .hostRefused, .metadataNotRemoved: .notAllowed
        case .hostUnavailable, .cancelled: .networkUnavailable
        case .rateLimited(let retryAfter): .rateLimited(retryAfter: retryAfter)
        case .unauthorized: .unauthorized
        case .unsupportedFormat, .encodingFailed, .malformedData, .unsupportedVersion, .chunkOutOfRange,
             .chunkMismatch, .contentMismatch, .incomplete, .fileAccessFailed:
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
        /// How its takedown goes, once nothing shows it any more; nil while something may.
        var takedown: Takedown?

        /// The photo as its upload answered: its identifier and where the host keeps it and its thumbnail.
        var answer: Listing.Photo {
            Listing.Photo(id: photo, url: hosted.url, thumbnailURL: hosted.thumbnailURL)
        }

        /// The name of its file, made from the upload's key and the photo's identifier.
        var name: String {
            Self.name(write: write, photo: photo)
        }

        /// The name of the file of the copy the upload `write` made of the photo `photo`: the SHA-256 of their names,
        /// `<write>-<photo>`, each in hex, itself in hex. So it's 64 characters whatever the identifiers' length, which
        /// every disk takes, where the two names joined may be over 500.
        static func name(write: ListingWrite.ID, photo: Listing.Photo.ID) -> String {
            let pair = "\(ListingFiles.name(for: write))-\(ListingFiles.name(for: photo))"
            return Hex.encode(SHA256.hash(data: Data(pair.utf8)))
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

    /// Every copy of a photo the journal keeps; none when it can't be read, which is logged.
    func keptPhotos() -> [PhotoEntry] {
        do {
            return try journal.photoEntries()
        } catch {
            log.error("Couldn't read the photos in the journal: \(error)")
            return []
        }
    }

    /// Keeps `entry` in the journal as `change` left it, logging a failure. A change a data wipe came after keeps
    /// nothing.
    func keep(_ entry: PhotoEntry, for change: Change) {
        guard change.wipes == wipeCount else {
            log.debug("An upload answered after a data wipe: kept nothing")
            return
        }
        save(entry)
    }

    /// Keeps `entry` in the journal, logging a failure.
    func save(_ entry: PhotoEntry) {
        do {
            try journal.save(entry)
        } catch {
            log.error("Couldn't keep the photo \(redacted: entry.photo) in the journal: \(error)")
        }
    }

    /// Keeps `new` in the journal in place of `old`, unless the copy's file changed since `old` was read, logging a
    /// failure.
    func replace(_ old: PhotoEntry, with new: PhotoEntry) {
        do {
            guard try journal.photoEntry(named: old.name) == old else { return }
            try journal.save(new)
        } catch {
            log.error("Couldn't keep the photo \(redacted: old.photo) in the journal: \(error)")
        }
    }

    /// Forgets `entry` in the journal, unless its file changed since it was read, logging a failure.
    func forgetPhoto(_ entry: PhotoEntry) {
        do {
            guard try journal.photoEntry(named: entry.name) == entry else { return }
            try journal.removePhoto(named: entry.name)
        } catch {
            log.error("Couldn't forget the photo \(redacted: entry.photo) in the journal: \(error)")
        }
    }
}

extension AreaListingService.Journal {
    /// Every photo entry it holds that this kit reads: a file in a newer version is left as it is, and one that can't
    /// be read is removed.
    func photoEntries() throws -> [AreaListingService.PhotoEntry] {
        try store.contentsOfDirectory(at: photoFolder).compactMap { name in try photoEntry(named: name) }
    }

    /// The entry the photo file `name` holds; nil for none, a newer version, or one that can't be read or an older
    /// version kept that this one doesn't, which is removed.
    func photoEntry(named name: String) throws -> AreaListingService.PhotoEntry? {
        let path = photoPath(of: name)
        guard let bytes = try store.load(path) else { return nil }
        switch ListingFiles.decode(AreaListingService.PhotoEntry.self, from: bytes) {
        case .value(let entry):
            return entry
        case .newer:
            return nil
        case .malformed, .retired:
            try store.remove(path)
            return nil
        }
    }

    /// Keeps `entry`, replacing what its file held.
    func save(_ entry: AreaListingService.PhotoEntry) throws {
        try store.save(ListingFiles.encode(entry), to: photoPath(of: entry.name))
    }

    /// Forgets the photo file `name`.
    func removePhoto(named name: String) throws {
        try store.remove(photoPath(of: name))
    }

    /// The folder the photo entries are kept in: "photos", beside the listings'.
    private var photoFolder: String {
        "\(directory)/photos"
    }

    /// The path of the photo file `name`.
    private func photoPath(of name: String) -> String {
        "\(photoFolder)/\(name)"
    }
}

// MARK: Coding

extension AreaListingService.PhotoEntry: Codable {
    private enum CodingKeys: String, CodingKey {
        case write, photo, url, thumbnailURL, contentHash, thumbnailHash, width, height, mimeType, byteCount
        case takedown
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
        takedown = try container.decodeIfPresent(AreaListingService.Takedown.self, forKey: .takedown)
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
        try container.encodeIfPresent(takedown, forKey: .takedown)
    }
}
