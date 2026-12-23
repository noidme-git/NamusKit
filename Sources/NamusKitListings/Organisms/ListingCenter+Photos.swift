import Foundation
import NamusKitCore

// A draft's photos: kept on the device, uploaded as they're added, waited for by the change that sends them, and their
// uploaded copies deleted once nothing shows them.
extension ListingCenter {
    /// Adds a photo to a draft, after its other photos, and starts uploading it at once: through the outbox, under a
    /// key of its own, so it goes once, even across a relaunch. The draft records the uploaded copy once the backend
    /// keeps it, and ``ListingsSnapshot/write(for:)`` with ``ListingWrite/Target/photo(_:)`` tells how the upload
    /// goes.
    ///
    /// Prepare the bytes first, as NamusKitMedia's `PhotoProcessor` does, so they carry no metadata, location
    /// included. They stay on the device while a draft or a change on its way shows the photo.
    ///
    /// - Parameters:
    ///   - data: The encoded image.
    ///   - contentType: The image's media type, such as "image/jpeg".
    ///   - caption: What VoiceOver reads for the photo; nil to read the listing's title.
    ///   - draftID: The draft.
    /// - Returns: The photo, with no address until it's uploaded.
    /// - Throws: ``ListingsError/invalid(_:)`` with ``ListingProblem/Kind/tooLong(maximum:)`` for the photos when it's
    ///   over the policy's ``Policy/maximumPhotoByteCount``, ``ListingsError/notFound`` for a draft the centre doesn't
    ///   hold, ``ListingsError/notAllowed`` while the draft is being sent, ``ListingsError/unexpected`` when the
    ///   bytes can't be kept, and ``ListingsError/malformed`` when the upload can't be queued, which leaves the photo
    ///   in the draft for submitting to upload.
    public func addPhoto(
        _ data: Data,
        contentType: String,
        caption: String? = nil,
        to draftID: ListingDraft.ID
    ) async throws(ListingsError) -> Listing.Photo {
        let maximum = policy.maximumPhotoByteCount
        guard data.count <= maximum else {
            log.warning("Refused a photo of \(data.count) bytes for the draft \(redacted: draftID): over \(maximum)")
            throw .invalid([ListingProblem(.photos, .tooLong(maximum: maximum))])
        }
        guard var draft = current.drafts.first(where: { $0.id == draftID }) else { throw .notFound }
        guard !isBeingSent(draftID) else { throw .notAllowed }
        let photo = Listing.Photo(id: Listing.Photo.ID(), caption: caption)
        do {
            try files.savePhoto(.init(contentType: contentType, data: data), named: ListingFiles.name(for: photo.id))
        } catch {
            log.error("Couldn't keep a photo for the draft \(redacted: draftID): \(error)")
            throw .unexpected
        }
        draft.content.photos.append(photo)
        draft.modificationDate = now()
        draft.refusal = nil
        keep(draft)
        log.info("Added a photo to the draft \(redacted: draftID)")
        try await startUploads(of: [photo])
        return photo
    }

    /// Tries a draft's photo's upload again at once, as a photo grid's Try Again does: one refused, or never queued, is
    /// queued again, and one waiting for the network goes without waiting out its backoff. A photo already uploaded
    /// is left as it is.
    ///
    /// - Parameter id: The photo, as a draft shows it.
    /// - Throws: ``ListingsError/notFound`` for a photo no draft shows, and ``ListingsError/malformed`` when the upload
    ///   can't be queued.
    public func retryUpload(of id: Listing.Photo.ID) async throws(ListingsError) {
        guard let photo = current.drafts.lazy.flatMap(\.content.photos).first(where: { $0.id == id }) else {
            throw .notFound
        }
        guard photo.url == nil else { return }
        log.info("Trying the upload of the photo \(redacted: id) again")
        if let upload = upload(of: id), upload.isOnItsWay {
            await outbox.retry(for: upload.target.destination)
        } else {
            try await startUploads(of: [photo])
        }
    }

    /// The bytes of a photo added on this device, while a draft or a change on its way shows it; nil for any other
    /// photo.
    public func photoData(_ id: Listing.Photo.ID) async -> Data? {
        guard case .value(let photo)? = try? files.loadPhoto(named: ListingFiles.name(for: id)) else { return nil }
        return photo.data
    }

    // MARK: Helpers

    /// Queues the upload of each of `photos` that has no address, unless its upload is on its way: one refused before
    /// is tried again.
    func startUploads(of photos: [Listing.Photo]) async throws(ListingsError) {
        for photo in photos where photo.url == nil && upload(of: photo.id)?.isOnItsWay != true {
            _ = try await enqueue(.uploadPhoto(photo.id))
        }
    }

    /// Records the uploaded copy of a photo in the drafts and the changes on their way that show it, or, when nothing
    /// shows it any more, as when it was removed while it went, deletes it.
    func recordUpload(_ copy: Listing.Photo) async {
        for index in current.drafts.indices {
            guard let position = current.drafts[index].content.photos.firstIndex(where: { $0.id == copy.id }) else {
                continue
            }
            current.drafts[index].content.photos[position].url = copy.url
            saveFile(of: current.drafts[index])
        }
        for index in current.writes.indices where current.writes[index].isOnItsWay {
            if current.writes[index].request.record(copy) {
                saveFile(of: current.writes[index])
            }
        }
        guard !shownPhotos().contains(copy.id) else { return }
        log.info("A photo removed while it uploaded is uploaded: deleting it")
        _ = try? await enqueue(.deletePhoto(copy))
    }

    /// Deletes the uploaded copies of `photos` that this device added and nothing shows any more, and takes back
    /// their uploads still on their way, or refused, instead when the backend can't have them yet. Call it once
    /// they're gone from the drafts, before their files are removed.
    func dropUploads(of photos: [Listing.Photo]) async {
        let shown = shownPhotos()
        let addedHere = Set((try? files.names(in: .photos)) ?? [])
        for photo in photos where !shown.contains(photo.id) && addedHere.contains(ListingFiles.name(for: photo.id)) {
            if let url = photo.url {
                _ = try? await enqueue(.deletePhoto(Listing.Photo(id: photo.id, url: url)))
            } else if let upload = upload(of: photo.id) {
                // A refused upload, or one taken back, leaves nothing to delete; one the backend may have has its copy
                // deleted once its answer is recorded.
                _ = await cancel(upload.id)
            }
        }
    }

    /// Fails each change on its way that waits for the photo `id` to upload, with the error its upload failed with.
    func failWaiting(for id: Listing.Photo.ID, with error: ListingsError) {
        for write in current.writes where write.isOnItsWay && write.request.waitsForUpload(of: id) {
            fail(write.id, with: error)
        }
    }

    /// The changes on their way that wait on the device for photos to upload before they go: a new listing or an
    /// edit with a photo that has no address yet, and a change made after one of them about the same thing, so the
    /// changes to one thing still go in the order they were made.
    func writesWaitingForUploads() -> Set<ListingWrite.ID> {
        var waiting: Set<ListingWrite.ID> = []
        var targets: Set<ListingWrite.Target> = []
        for write in current.writes where write.isOnItsWay {
            if write.request.waitsForUpload() || targets.contains(write.target) {
                waiting.insert(write.id)
                targets.insert(write.target)
            }
        }
        return waiting
    }

    /// Hands the outbox, in the order they were made, the changes it kept back that no longer wait for uploads.
    func sendWritesNoLongerWaiting() async {
        guard !keptBack.isEmpty else { return }
        let waiting = writesWaitingForUploads()
        let ready = current.writes.filter { keptBack.contains($0.id) && !waiting.contains($0.id) }.map(\.id)
        keptBack.subtract(ready)
        keptBack.formIntersection(current.writes.lazy.filter(\.isOnItsWay).map(\.id))
        for id in ready {
            guard let write = current.writes.first(where: { $0.id == id }), write.isOnItsWay else { continue }
            log.info("The \(public: write.request.kindName) \(redacted: id) waited for its photos: it goes")
            await send(write)
        }
    }

    /// The upload of the photo `id` the centre holds: on its way, or refused; nil when there's none.
    func upload(of id: Listing.Photo.ID) -> ListingWrite? {
        current.writes.last { $0.request == .uploadPhoto(id) }
    }

    /// The photos a draft, a change on its way or one of the person's listings shows.
    private func shownPhotos() -> Set<Listing.Photo.ID> {
        let contents = current.drafts.map(\.content) + current.ownListings.map(\.content)
            + current.writes.compactMap { $0.isOnItsWay ? $0.request.content : nil }
        return Set(contents.flatMap { $0.photos.map(\.id) })
    }
}

extension ListingWrite.Request {
    /// Whether the request sends a photo that has no address yet: the photo `id`, or any when it's nil.
    func waitsForUpload(of id: Listing.Photo.ID? = nil) -> Bool {
        content?.photos.contains { $0.url == nil && (id == nil || $0.id == id) } ?? false
    }

    /// Records `copy` as the uploaded copy of its photo in the content the request sends, where it has no address
    /// yet.
    ///
    /// - Returns: Whether the request changed.
    mutating func record(_ copy: Listing.Photo) -> Bool {
        switch self {
        case .create(let draft, let category, var content):
            guard content.record(copy) else { return false }
            self = .create(draft, in: category, content)
        case .update(let id, let category, var content, let baseRevision, let draft):
            guard content.record(copy) else { return false }
            self = .update(id, in: category, content, baseRevision: baseRevision, draft: draft)
        default:
            return false
        }
        return true
    }
}

extension ListingContent {
    /// Records `copy` as the uploaded copy of its photo, where the content shows it with no address yet.
    ///
    /// - Returns: Whether the content changed.
    fileprivate mutating func record(_ copy: Listing.Photo) -> Bool {
        guard let index = photos.firstIndex(where: { $0.id == copy.id && $0.url == nil }) else { return false }
        photos[index].url = copy.url
        return true
    }
}
