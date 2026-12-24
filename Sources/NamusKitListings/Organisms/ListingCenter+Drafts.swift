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
    /// photos it no longer shows go: their uploaded copies are deleted, and their files removed.
    ///
    /// The draft keeps the listing it edits, the revision it began from, and the uploaded copy of each photo it still
    /// shows, whatever `draft` says, so a copy of it made before an upload landed loses nothing.
    ///
    /// - Throws: ``ListingsError/notAllowed`` while the draft is being sent.
    public func saveDraft(_ draft: ListingDraft) async throws(ListingsError) {
        guard !isBeingSent(draft.id) else { throw .notAllowed }
        var draft = draft
        var removedPhotos: [Listing.Photo] = []
        if let kept = current.drafts.first(where: { $0.id == draft.id }) {
            draft.listingID = kept.listingID
            draft.baseRevision = kept.baseRevision
            draft.creationDate = kept.creationDate
            for index in draft.content.photos.indices {
                let id = draft.content.photos[index].id
                if let photo = kept.content.photos.first(where: { $0.id == id }) {
                    draft.content.photos[index].takeAddresses(of: photo)
                }
            }
            removedPhotos = kept.content.photos.filter { photo in
                !draft.content.photos.contains { $0.id == photo.id }
            }
            if kept.content != draft.content || kept.categoryID != draft.categoryID {
                draft.refusal = nil
            }
        }
        draft.modificationDate = now()
        keep(draft)
        log.debug("Kept the draft \(redacted: draft.id)")
        await dropUploads(of: removedPhotos)
        removeUnusedPhotos()
    }

    /// Discards a draft, deleting the uploaded copies of its photos and removing their files. A submit already on its
    /// way still goes, with its photos.
    public func discardDraft(_ id: ListingDraft.ID) async {
        guard let draft = current.drafts.first(where: { $0.id == id }) else { return }
        removeDraft(id)
        publish()
        log.info("Discarded the draft \(redacted: id)")
        await dropUploads(of: draft.content.photos)
        removeUnusedPhotos()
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

    /// Sends a draft to the backend: a new listing, or the edit of one. Its content is fitted to its schema first. It
    /// waits on the device for its photos still uploading, and tries again the upload of any that was refused; when
    /// an upload fails, it fails with it. The draft stays, and can't be changed, until the backend applies it, when it
    /// goes; when the backend refuses it, it keeps the reason.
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
        let request: ListingWrite.Request = if let listingID = draft.listingID {
            .update(listingID, in: categoryID, content, baseRevision: draft.baseRevision, draft: id)
        } else {
            .create(id, in: categoryID, content)
        }
        let write = try await enqueue(request)
        try await startUploads(of: content.photos)
        return write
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
    func isBeingSent(_ id: ListingDraft.ID) -> Bool {
        current.writes.contains { write in
            switch write.request {
            case .create(let draftID, _, _), .update(_, _, _, _, let draftID): write.isOnItsWay && draftID == id
            default: false
            }
        }
    }
}
