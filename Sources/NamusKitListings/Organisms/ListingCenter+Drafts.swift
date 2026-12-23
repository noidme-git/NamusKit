import Foundation
import NamusKitCore

// Listings being written on the device, their photos, and submitting them.
extension ListingCenter {
    /// Starts a draft of a new listing, kept until it's submitted or discarded.
    ///
    /// - Parameter category: The listing's category, when the person picked it first; nil until they pick one.
    public func makeDraft(in category: ListingCategory.ID? = nil) -> ListingDraft {
        let date = now()
        let draft = ListingDraft(categoryID: category, creationDate: date, modificationDate: date)
        keep(draft)
        log.info("Started the draft \(redacted: draft.id)")
        return draft
    }

    /// Starts a draft that edits one of the person's listings, or gives back the one already started.
    ///
    /// - Throws: ``ListingsError/notAllowed`` for someone else's listing, or one whose state doesn't let it be edited,
    ///   and the backend's error when it has to be read and can't be.
    public func makeDraft(editing id: Listing.ID) async throws(ListingsError) -> ListingDraft {
        if let draft = current.drafts.first(where: { $0.listingID == id }) {
            return draft
        }
        let listing = try await known(id)
        guard listing.owner == account, ownerMoves(for: id).contains(.edit) else { throw .notAllowed }
        if let draft = current.drafts.first(where: { $0.listingID == id }) {
            return draft
        }
        let date = now()
        let draft = ListingDraft(
            listingID: id,
            baseRevision: listing.revision,
            categoryID: listing.categoryID,
            content: listing.content,
            creationDate: date,
            modificationDate: date
        )
        keep(draft)
        log.info("Started the draft \(redacted: draft.id) editing \(redacted: id)")
        return draft
    }

    /// Keeps what the person wrote in a draft, dated now. A changed draft loses the backend's last refusal, and the
    /// files of photos it no longer shows go.
    ///
    /// The draft keeps the listing it edits and the revision it began from, whatever `draft` says.
    ///
    /// - Throws: ``ListingsError/notAllowed`` while the draft is being sent.
    public func saveDraft(_ draft: ListingDraft) async throws(ListingsError) {
        guard !isBeingSent(draft.id) else { throw .notAllowed }
        var draft = draft
        if let kept = current.drafts.first(where: { $0.id == draft.id }) {
            draft.listingID = kept.listingID
            draft.baseRevision = kept.baseRevision
            draft.creationDate = kept.creationDate
            if kept.content != draft.content || kept.categoryID != draft.categoryID {
                draft.refusal = nil
            }
        }
        draft.modificationDate = now()
        keep(draft)
        removeUnusedPhotos()
        log.debug("Kept the draft \(redacted: draft.id)")
    }

    /// Discards a draft and the files of its photos. A submit already on its way still goes.
    public func discardDraft(_ id: ListingDraft.ID) async {
        guard current.drafts.contains(where: { $0.id == id }) else { return }
        removeDraft(id)
        publish()
        removeUnusedPhotos()
        log.info("Discarded the draft \(redacted: id)")
    }

    /// Adds a photo to a draft, after its other photos, keeping its bytes on the device until it's uploaded with the
    /// listing.
    ///
    /// Prepare the bytes first, as NamusKitMedia's `PhotoProcessor` does, so they carry no metadata, location
    /// included.
    ///
    /// - Parameters:
    ///   - data: The encoded image.
    ///   - contentType: The image's media type, such as "image/jpeg".
    ///   - caption: What VoiceOver reads for the photo; nil to read the listing's title.
    ///   - draftID: The draft.
    /// - Returns: The photo, with no address until it's uploaded.
    /// - Throws: ``ListingsError/invalid(_:)`` with ``ListingProblem/Kind/tooLong(maximum:)`` for the photos when it's
    ///   over the policy's ``Policy/maximumPhotoByteCount``, ``ListingsError/notFound`` for a draft the centre doesn't
    ///   hold, ``ListingsError/notAllowed`` while the draft is being sent, and ``ListingsError/unexpected`` when the
    ///   bytes can't be kept.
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
        return photo
    }

    /// The bytes of a photo added on this device and not uploaded yet; nil for any other photo.
    public func photoData(_ id: Listing.Photo.ID) async -> Data? {
        guard case .value(let photo)? = try? files.loadPhoto(named: ListingFiles.name(for: id)) else { return nil }
        return photo.data
    }

    /// The problems a draft has against its category's schema, today, in the schema's order: for an edit of a listing
    /// that has been live, the attributes it may no longer change too. A draft with no category, or one the
    /// catalogue doesn't hold with a schema, has that problem alone.
    public func problems(in draft: ListingDraft) -> [ListingProblem] {
        guard let categoryID = draft.categoryID else { return [ListingProblem(.category, .missing)] }
        guard let schema = current.categories?[categoryID]?.schema else {
            return [ListingProblem(.category, .notAnOption)]
        }
        var problems = schema.problems(in: draft.content, today: today())
        if let listing = draft.listingID.flatMap(current.listing), listing.postedDate != nil {
            problems += schema.problems(changing: listing.content, to: draft.content)
        }
        return problems
    }

    /// Sends a draft to the backend: a new listing, or the edit of one. Its content is fitted to its schema first,
    /// and its photos are uploaded before it. The draft stays, and can't be changed, until the backend applies it,
    /// when it goes; when the backend refuses it, it keeps the reason.
    ///
    /// - Returns: The change's key.
    /// - Throws: ``ListingsError/notFound`` for a draft the centre doesn't hold, ``ListingsError/duplicate`` while
    ///   it's being sent, and ``ListingsError/invalid(_:)`` with its ``problems(in:)``.
    public func submit(_ id: ListingDraft.ID) async throws(ListingsError) -> ListingWrite.ID {
        guard let draft = current.drafts.first(where: { $0.id == id }) else { throw .notFound }
        guard !isBeingSent(id) else { throw .duplicate }
        let problems = problems(in: draft)
        guard problems.isEmpty, let categoryID = draft.categoryID,
              let schema = current.categories?[categoryID]?.schema else {
            log.info("The draft \(redacted: id) wasn't sent: it has \(problems.count) problems")
            throw .invalid(problems)
        }
        let content = schema.fitted(draft.content)
        if let listingID = draft.listingID {
            let request = ListingWrite.Request.update(
                listingID, in: categoryID, content, baseRevision: draft.baseRevision, draft: id
            )
            return try await enqueue(request)
        }
        return try await enqueue(.create(id, in: categoryID, content))
    }

    // MARK: Helpers

    /// Puts `draft` first among the drafts, keeps it for the next launch, and publishes.
    func keep(_ draft: ListingDraft) {
        current.drafts.removeAll { $0.id == draft.id }
        current.drafts.insert(draft, at: 0)
        saveFile(of: draft)
        publish()
    }

    /// Drops the draft `id` and its file.
    func removeDraft(_ id: ListingDraft.ID) {
        guard current.drafts.contains(where: { $0.id == id }) else { return }
        current.drafts.removeAll { $0.id == id }
        removeFile(of: id, in: .drafts)
    }

    /// Whether a submit of the draft `id` is on its way.
    private func isBeingSent(_ id: ListingDraft.ID) -> Bool {
        current.writes.contains { write in
            switch write.request {
            case .create(let draftID, _, _), .update(_, _, _, _, let draftID): write.isOnItsWay && draftID == id
            default: false
            }
        }
    }
}
