import CryptoKit
import Foundation
import NamusKitCore
import NamusKitMedia
import NamusKitWire

// Photos: prepared here, published to the photo host, kept in the journal, and taken down once nothing shows them.
extension AreaListingService {
    /// Prepares the photo with ``Policy/photoSettings``, publishes it and its thumbnail to the photo host, and keeps
    /// the copy in the journal. The host gets only what the service prepared: whatever the bytes held, it publishes
    /// them upright, downscaled, re-encoded and stripped of all metadata, location included. The same upload sent
    /// again, even after a relaunch, gets its first answer and publishes nothing more. The copies waiting to be taken
    /// down whose next try is due go after it.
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
        let hosted = try await hosting(photo.id) { () async throws(MediaError) in
            let prepared = try await processor.prepare(.data(photo.data), settings: policy.photoSettings)
            return try await photos.publish(prepared)
        }
        let entry = PhotoEntry(write: key, photo: photo.id, hosted: hosted)
        keep(entry, for: change)
        log.info("Uploaded the photo \(redacted: photo.id): \(hosted.byteCount) bytes, \(public: hosted.pixelSize)")
        await takeDown()
        return entry.answer
    }

    /// Takes the copies of the photo uploaded here off the photo host at once, and forgets them, with the copies
    /// waiting to be taken down whose next try is due. Deleting a photo with no copy here changes nothing.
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

    // MARK: Taking photos down

    /// Takes the copies of the photos `ids` uploaded here off the host at once, unless one of the owner's listings
    /// kept here still shows them, and with them every copy waiting to be taken down whose next try is due. A copy the
    /// host doesn't take down waits in the journal for its next try; a file another copy kept here shares stays on the
    /// host.
    ///
    /// - Returns: What the host answered for each photo whose copy it didn't take down.
    @discardableResult
    func takeDown(_ ids: Set<Listing.Photo.ID> = []) async -> [Listing.Photo.ID: MediaError] {
        guard let photos else { return [:] }
        let shown = shownPhotos()
        var copies = keptPhotos()
        for index in copies.indices {
            var copy = copies[index]
            guard ids.contains(copy.photo), !shown.contains(copy.photo) else { continue }
            copy.takedown = copy.takedown ?? Takedown()
            copy.takedown?.nextTry = nil
            guard copy != copies[index] else { continue }
            save(copy)
            copies[index] = copy
        }
        return await removeDueCopies(of: copies, from: photos)
    }

    /// Takes the copies among `copies` whose takedown is due off `host`, and forgets each it took down, or whose file a
    /// copy kept here shares, which stays on the host. `copies` is the journal as read once: only the copy about to
    /// go is read again, since another call may have changed or forgotten it meanwhile.
    ///
    /// - Returns: What the host answered for each photo whose copy it didn't take down.
    private func removeDueCopies(
        of copies: [PhotoEntry],
        from host: any PhotoHost
    ) async -> [Listing.Photo.ID: MediaError] {
        let date = now()
        let keptFiles = Set(copies.lazy.filter { $0.takedown == nil }.map(\.hosted.contentHash))
        var failures: [Listing.Photo.ID: MediaError] = [:]
        var removedCount = 0
        var waitingCount = 0
        for copy in copies where copy.takedown?.isDue(at: date) == true {
            guard keptPhoto(copy.photo, uploadedBy: copy.write) == copy else { continue }
            if !keptFiles.contains(copy.hosted.contentHash) {
                do {
                    try await host.remove(copy.hosted)
                } catch {
                    failures[copy.photo] = error
                    if record(error, against: copy) {
                        waitingCount += 1
                    }
                    continue
                }
            }
            forgetPhoto(copy)
            removedCount += 1
        }
        if removedCount > 0 || !failures.isEmpty {
            log.debug("Took down \(removedCount) photos; \(waitingCount) wait in the journal")
        }
        return failures
    }

    /// Records that the host failed `copy`'s takedown with `error`: the copy waits for its next try or, refused too
    /// often, is given up and forgotten, its file left on the host. Nothing changes once the journal no longer holds
    /// `copy` as it was.
    ///
    /// - Returns: Whether the copy waits for its next try.
    private func record(_ error: MediaError, against copy: PhotoEntry) -> Bool {
        guard let next = copy.takedown?.failed(with: error, at: now()) else {
            let limit = Takedown.refusalLimit
            log.error("Gave up taking down the photo \(redacted: copy.photo), which the host refused \(limit) times")
            forgetPhoto(copy)
            return false
        }
        log.warning("Couldn't take down the photo \(redacted: copy.photo), which waits: \(error)")
        var waiting = copy
        waiting.takedown = next
        replace(copy, with: waiting)
        return true
    }

    /// The photos the owner's listings kept here show, in whatever state, and those the older versions of them that
    /// the area may still serve show.
    private func shownPhotos() -> Set<Listing.Photo.ID> {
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

    /// How the takedown of a copy goes, from when nothing shows it any more until the host takes it down: the copy is
    /// tried at once, and again after each failure once a wait is over, a minute after the first and twice as long
    /// after each one after, up to a day. The host refusing it ``refusalLimit`` times gives it up, and the copy is
    /// forgotten, left on the host; a host out of reach, asking for a wait or not taking the credential never does.
    struct Takedown: Codable, Sendable, Hashable {
        /// How long it waits after a failure, by how many failures came in a row.
        static let backoff = Backoff(initialDelay: .seconds(60), maximumDelay: .seconds(86_400), jitter: 0)
        /// How many times the host refuses it before it's given up.
        static let refusalLimit = 5

        /// How many tries in a row the host failed.
        var failures = 0
        /// How many of those tries the host refused it.
        var refusals = 0
        /// When it's tried next; nil to try it at once.
        var nextTry: Date?

        /// Whether it's tried at `date`.
        func isDue(at date: Date) -> Bool {
            nextTry.map { $0 <= date } ?? true
        }

        /// The takedown after the host failed it with `error` at `date`: tried again once its wait is over; nil once
        /// the host has refused it ``refusalLimit`` times, when it's given up.
        func failed(with error: MediaError, at date: Date) -> Takedown? {
            var next = self
            next.failures += 1
            if error == .hostRefused {
                next.refusals += 1
                guard next.refusals < Self.refusalLimit else { return nil }
            }
            let wait = Self.backoff.delay(afterFailures: next.failures, randomUnit: 0)
            next.nextTry = date.addingTimeInterval(wait.timeInterval)
            return next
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
    private func save(_ entry: PhotoEntry) {
        do {
            try journal.save(entry)
        } catch {
            log.error("Couldn't keep the photo \(redacted: entry.photo) in the journal: \(error)")
        }
    }

    /// Keeps `new` in the journal in place of `old`, unless the copy's file changed since `old` was read, logging a
    /// failure.
    private func replace(_ old: PhotoEntry, with new: PhotoEntry) {
        do {
            guard try journal.photoEntry(named: old.name) == old else { return }
            try journal.save(new)
        } catch {
            log.error("Couldn't keep the photo \(redacted: old.photo) in the journal: \(error)")
        }
    }

    /// Forgets `entry` in the journal, unless its file changed since it was read, logging a failure.
    private func forgetPhoto(_ entry: PhotoEntry) {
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
