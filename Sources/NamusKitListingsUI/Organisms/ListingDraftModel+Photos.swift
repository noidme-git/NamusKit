import Foundation
import NamusKitListings
import NamusKitUI

// The draft's photos: added through the centre, which uploads each at once, and each upload shown as the centre
// reports it, for a `PhotoSlotGrid`'s upload control and its Try Again.
extension ListingDraftModel {
    /// Adds a photo after the draft's others, through the centre, which keeps its bytes and starts its upload.
    ///
    /// Prepare the bytes first, as NamusKitMedia's `PhotoProcessor` does, so they carry no metadata.
    ///
    /// - Parameters:
    ///   - data: The encoded image.
    ///   - contentType: Its media type, such as "image/jpeg".
    ///   - caption: What VoiceOver reads for it; nil for the listing's title.
    /// - Throws: The centre's error, such as ``NamusKitListings/ListingsError/invalid(_:)`` for a photo over its size.
    public func addPhoto(_ data: Data, contentType: String, caption: String? = nil) async throws(ListingsError) {
        await flush()
        let photo: Listing.Photo
        do throws(ListingsError) {
            photo = try await center.addPhoto(data, contentType: contentType, caption: caption, to: draft.id)
        } catch {
            log.warning("Couldn't add a photo to the draft \(redacted: draft.id): \(error)")
            throw error
        }
        draft.content.photos.append(photo)
        log.info("Added a photo to the draft \(redacted: draft.id)")
        checkProblems()
        showUploads(in: await center.snapshot)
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

    /// How far the upload of `photo` has got, as a `PhotoSlotGrid` shows it: complete once it has an address.
    func upload(of photo: Listing.Photo) -> TransferState {
        guard photo.url == nil else { return .complete }
        guard !retrying.contains(photo.id) else { return .waiting }
        return uploads[photo.id] ?? .waiting
    }

    // MARK: Helpers

    /// Takes from `snapshot` how far each upload of the draft's photos has got, and the address of each the backend
    /// keeps now, which the centre recorded in its copy of the draft.
    func showUploads(in snapshot: ListingsSnapshot) {
        let kept = snapshot.drafts.first { $0.id == draft.id }?.content.photos ?? []
        var photos = draft.content.photos
        var states: [Listing.Photo.ID: TransferState] = [:]
        for index in photos.indices where photos[index].url == nil {
            let id = photos[index].id
            if let url = kept.first(where: { $0.id == id })?.url {
                photos[index].url = url
            } else if let write = snapshot.write(for: .photo(id)), case .uploadPhoto = write.request {
                states[id] = Self.transferState(of: write.state)
            }
        }
        if uploads != states {
            uploads = states
        }
        if photos != draft.content.photos {
            draft.content.photos = photos
            checkProblems()
        }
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
