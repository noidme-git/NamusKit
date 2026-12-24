import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

// The draft's photos: added through the centre, which uploads each at once and is the one source of each photo the
// draft takes; each upload shown as the centre reports it, for a `PhotoSlotGrid`'s upload control and its Try Again;
// and each photo removed kept with the centre until its Undo has gone.
extension ListingDraftModel {
    /// Photos the person removed from the draft whose Undo hasn't gone: a toast's item, as ``photoRemoval`` gives it.
    public struct PhotoRemoval: Identifiable, Equatable, Sendable {
        /// Which removal it is: each one the person makes while the Undo of those before it shows has another, so its
        /// toast shows anew.
        public let id: Int
        /// How many photos Undo puts back: every one removed since the last Undo went.
        public let count: Int
    }

    /// Adds a photo after the draft's others, through the centre, which keeps its bytes and starts its upload. A change
    /// to the draft kept meanwhile waits until the centre has the photo, so it's never lost.
    ///
    /// Prepare the bytes first, as NamusKitMedia's `PhotoProcessor` does, so they carry no metadata.
    ///
    /// - Parameters:
    ///   - data: The encoded image.
    ///   - contentType: Its media type, such as "image/jpeg".
    ///   - caption: What VoiceOver reads for it; nil for the listing's title.
    /// - Throws: The centre's error, such as ``NamusKitListings/ListingsError/invalid(_:)`` for a photo over its size.
    ///   One the centre kept although its upload couldn't be queued is in the draft all the same, for submitting to
    ///   upload.
    public func addPhoto(_ data: Data, contentType: String, caption: String? = nil) async throws(ListingsError) {
        let draftID = draft.id
        let added = await queueWrite { [weak self, center] () async -> Result<Listing.Photo, ListingsError>? in
            guard let self else { return nil }
            let known = Set((draft.content.photos + removedPhotos.map(\.photo)).map(\.id))
            let result: Result<Listing.Photo, ListingsError>
            do throws(ListingsError) {
                let photo = try await center.addPhoto(data, contentType: contentType, caption: caption, to: draftID)
                result = .success(photo)
            } catch {
                result = .failure(error)
            }
            // The centre's copy is the one source of the photo: it may keep one whose upload it couldn't queue.
            let kept = await center.snapshot.drafts.first { $0.id == draftID }?.content.photos ?? []
            take(kept.filter { !known.contains($0.id) })
            return result
        }.value
        guard let added else { return }
        switch added {
        case .success:
            log.info("Added a photo to the draft \(redacted: draftID)")
            showUploads(in: await center.snapshot)
        case .failure(let error):
            log.warning("Couldn't add a photo to the draft \(redacted: draftID): \(error)")
            throw error
        }
    }

    /// Tries a photo's upload again through the centre, as a `PhotoSlotGrid`'s Try Again does: the photo shows as
    /// waiting at once. A photo already uploaded, or no longer in the draft, is left as it is.
    ///
    /// - Parameter id: The photo, by the identifier ``photos`` gives it.
    public func retryUpload(of id: PhotoSlotGrid.Photo.ID) {
        guard let photo = draft.content.photos.first(where: { $0.id.rawValue == id }), photo.url == nil else { return }
        retrying.insert(photo.id)
        log.info("Trying a photo's upload again for the draft \(redacted: draft.id)")
        tasks.run(.retry(photo.id), Task { [weak self, center, log] in
            do throws(ListingsError) {
                try await center.retryUpload(of: photo.id)
            } catch {
                log.warning("Couldn't try a photo's upload again: \(error)")
            }
            let snapshot = await center.snapshot
            self?.retrying.remove(photo.id)
            self?.showUploads(in: snapshot)
        })
    }

    /// The photos removed whose Undo hasn't gone, as a toast's item: nil while there are none. Setting it to nil, as a
    /// toast does when it goes, lets them go: the centre then drops them, deletes their uploaded copies and their
    /// bytes, and Undo can no longer put them back.
    public var photoRemoval: Binding<PhotoRemoval?> {
        Binding(
            get: {
                self.removedPhotos.isEmpty ? nil : PhotoRemoval(id: self.removalCount, count: self.removedPhotos.count)
            },
            set: { removal in
                if removal == nil {
                    self.letPhotoRemovalGo()
                }
            }
        )
    }

    /// Puts back every photo removed since the last Undo went, each where it was, as a removal toast's Undo does.
    public func undoPhotoRemoval() {
        guard !removedPhotos.isEmpty else { return }
        let removed = removedPhotos
        removedPhotos = []
        edit { $0.content.photos = Self.puttingBack(removed, into: $0.content.photos) }
        log.info("Put back \(removed.count) photos removed from the draft \(redacted: draft.id)")
    }

    // MARK: Helpers

    /// A photo removed from the draft, and where it was.
    struct RemovedPhoto: Equatable, Sendable {
        /// The photo, its upload's address recorded as the centre reports it.
        var photo: Listing.Photo
        /// Its place in the draft's photos when it went.
        var index: Int
    }

    /// Shows the photos as `shown` has them, in its order: a photo that's gone from it is removed, kept until its Undo
    /// goes, and a removed one that's back is the draft's again.
    func arrangePhotos(_ shown: [PhotoSlotGrid.Photo]) {
        let photos = draft.content.photos
        let available = photos + removedPhotos.map(\.photo)
        let arranged = shown.compactMap { slot in available.first { $0.id.rawValue == slot.id } }
        let arrangedIDs = Set(arranged.map(\.id))
        // Each removal's photos go last place first, so putting them back in the reverse order rebuilds the draft.
        let removedNow = photos.indices.reversed().filter { !arrangedIDs.contains(photos[$0].id) }.map {
            RemovedPhoto(photo: photos[$0], index: $0)
        }
        removedPhotos.removeAll { arrangedIDs.contains($0.photo.id) }
        if !removedNow.isEmpty {
            removedPhotos += removedNow
            removalCount += 1
            log.info("Removed \(removedNow.count) photos from the draft \(redacted: draft.id) until their Undo goes")
        }
        edit { $0.content.photos = arranged }
    }

    /// Lets the photos removed go, their Undo gone: the centre drops them as the draft is kept, before any photo added
    /// after.
    func letPhotoRemovalGo() {
        guard !removedPhotos.isEmpty else { return }
        log.info("Let \(removedPhotos.count) photos removed from the draft \(redacted: draft.id) go")
        removedPhotos = []
        hasUnsavedChanges = true
        queueSave()
    }

    /// `photos` with each of `removed` back where it was, the last removed first.
    static func puttingBack(_ removed: [RemovedPhoto], into photos: [Listing.Photo]) -> [Listing.Photo] {
        var photos = photos
        for removal in removed.reversed() {
            photos.insert(removal.photo, at: min(removal.index, photos.count))
        }
        return photos
    }

    /// How far the upload of `photo` has got, as a `PhotoSlotGrid` shows it: complete once it has an address.
    func upload(of photo: Listing.Photo) -> TransferState {
        guard photo.url == nil else { return .complete }
        guard !retrying.contains(photo.id) else { return .waiting }
        return uploads[photo.id] ?? .waiting
    }

    /// Takes `photos`, which the centre added to its copy of the draft, after the draft's others.
    private func take(_ photos: [Listing.Photo]) {
        guard !photos.isEmpty else { return }
        draft.content.photos += photos
        checkProblems()
    }

    /// Takes from `snapshot` how far each upload of the draft's photos, and of those removed whose Undo hasn't gone,
    /// has got, and the address of each the backend keeps now, which the centre recorded in its copy of the draft.
    func showUploads(in snapshot: ListingsSnapshot) {
        let kept = snapshot.drafts.first { $0.id == draft.id }?.content.photos ?? []
        var states: [Listing.Photo.ID: TransferState] = [:]
        let photos = draft.content.photos.map { Self.uploaded($0, kept: kept, in: snapshot, states: &states) }
        let removed = removedPhotos.map { removal in
            var removal = removal
            removal.photo = Self.uploaded(removal.photo, kept: kept, in: snapshot, states: &states)
            return removal
        }
        if uploads != states {
            uploads = states
        }
        if removed != removedPhotos {
            removedPhotos = removed
        }
        if photos != draft.content.photos {
            draft.content.photos = photos
            checkProblems()
        }
    }

    /// `photo` with the address of its uploaded copy where `kept` records one; else as it is, with how far its upload
    /// has got in `states`.
    private static func uploaded(
        _ photo: Listing.Photo,
        kept: [Listing.Photo],
        in snapshot: ListingsSnapshot,
        states: inout [Listing.Photo.ID: TransferState]
    ) -> Listing.Photo {
        guard photo.url == nil else { return photo }
        if let url = kept.first(where: { $0.id == photo.id })?.url {
            var photo = photo
            photo.url = url
            return photo
        }
        if let write = snapshot.write(for: .photo(photo.id)), case .uploadPhoto = write.request {
            states[photo.id] = transferState(of: write.state)
        }
        return photo
    }

    /// What an upload's state shows as: on its way with no known progress while it's being sent.
    private static func transferState(of state: ListingWrite.State) -> TransferState {
        switch state {
        case .waiting: .waiting
        case .sending: .transferring(progress: nil)
        case .applied: .complete
        case .failed: .failed
        }
    }
}
