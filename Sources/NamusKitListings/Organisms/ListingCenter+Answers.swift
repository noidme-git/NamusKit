import Foundation
import NamusKitCore
import NamusKitSync

// What the backend answers the changes: applied to the snapshot and its files, or failed, and what the outbox gives
// up on by itself.
extension ListingCenter {
    /// Starts applying what the backend answers, for the centre's life.
    func followAnswers() {
        guard tasks.task(for: .answers) == nil else { return }
        let events = events
        tasks.run(.answers, Task { [weak self] in
            for await event in events {
                await self?.handle(event)
            }
        })
    }

    /// Starts following the outbox, for the changes it gives up on by itself, unless the centre follows it already.
    func followOutbox() async {
        guard tasks.task(for: .outboxUpdates) == nil else { return }
        let updates = await outbox.updates()
        tasks.run(.outboxUpdates, Task { [weak self] in
            for await update in updates {
                await self?.handle(update)
            }
        })
    }

    /// Applies what the transport tells of a change. The answer to a change the centre no longer holds, one made before
    /// a data wipe, is dropped, and a report version 1 queued is taken out of the outbox unsent.
    private func handle(_ event: ServiceTransport.Event) async {
        switch event {
        case .retired(let id, let destination):
            await outbox.cancel(id.rawValue, to: destination)
            log.notice("Took a report queued by version 1 out of the outbox: reports go to a report desk")
        case .started(let id):
            mark(id, as: .sending, from: .waiting)
        case .waiting(let id):
            mark(id, as: .waiting, from: .sending)
        case .answered(let id, _, _) where !current.writes.contains(where: { $0.id == id }):
            transport.letGo(id)
            log.debug("Dropped the answer to the change \(redacted: id), which the centre no longer holds")
        case .answered(let id, let destination, .success(let answer)):
            await apply(answer, of: id, destination: destination)
            transport.letGo(id)
        case .answered(let id, _, .failure(let error)):
            fail(id, with: error)
            transport.letGo(id)
            await sendWritesNoLongerWaiting()
        }
    }

    /// Fails a change the outbox gave up on by itself: one that expired, or one pushed out by the outbox's limit. A
    /// refusal comes with the backend's answer instead.
    private func handle(_ update: Outbox.Update) async {
        guard case .failed(let reason) = update.state, let id = ListingWrite.ID(rawValue: update.id) else { return }
        switch reason {
        case .expired: fail(id, with: .expired)
        case .evicted: fail(id, with: .limitReached)
        case .refused: return
        }
        await sendWritesNoLongerWaiting()
    }

    /// Applies the backend's answer to a change, in an order that leaves the change to be sent again after a crash
    /// at any step: the snapshot and its file first, then the outbox's receipt, then the change's own file. A listing
    /// posted or renewed has the allowances read again, since the use it held goes with it.
    private func apply( // swiftlint:disable:this cyclomatic_complexity - one case an answer
        _ answer: ServiceTransport.Answer,
        of id: ListingWrite.ID,
        destination: String
    ) async {
        switch answer {
        case .created(let listing, let draft), .updated(let listing, let draft):
            keepOwn(listing)
            removeDraft(draft)
        case .moved(let listing):
            keepOwn(listing)
        case .deleted(let listingID):
            current.ownListings.removeAll { $0.id == listingID }
            save(.ownListings)
        case .offer(let offer):
            keep(offer)
        case .savedSearch(let search):
            current.savedSearches.removeAll { $0.id == search.id }
            current.savedSearches.append(search)
            save(.savedSearches)
        case .deletedSearch(let searchID):
            current.savedSearches.removeAll { $0.id == searchID }
            save(.savedSearches)
        case .viewedSearch(let searchID, let date):
            noteViewed(searchID, at: date)
        case .savedListing(let listingID, let isSaved):
            confirmSaved(isSaved, for: listingID, by: id)
        case .uploadedPhoto(let copy):
            await recordUpload(copy)
        case .deletedPhoto:
            break
        }
        await outbox.acknowledge(id.rawValue, from: destination, as: .delivered)
        let request = current.writes.first { $0.id == id }?.request
        forget(id)
        appliedWrites.append(id)
        appliedWrites.removeFirst(max(0, appliedWrites.count - Self.rememberedWriteCount))
        publish()
        removeUnusedPhotos()
        log.info("Applied the \(public: request?.kindName ?? "change") \(redacted: id)")
        if let request {
            readAllowancesAgain(after: request)
        }
        await sendWritesNoLongerWaiting()
    }

    /// Marks a change failed, with `error`, a draft it sends refused, and, for a photo's upload, the changes that wait
    /// for it failed with it.
    func fail(_ id: ListingWrite.ID, with error: ListingsError) {
        guard let index = current.writes.firstIndex(where: { $0.id == id }), current.writes[index].isOnItsWay else {
            return
        }
        current.writes[index].state = .failed(error)
        let write = current.writes[index]
        saveFile(of: write)
        switch write.request {
        case .create(let draftID, _, _), .update(_, _, _, _, let draftID):
            refuse(draftID, with: error)
        case .uploadPhoto(let photoID):
            failWaiting(for: photoID, with: error)
        default:
            break
        }
        publish()
        log.warning("The \(public: write.request.kindName) \(redacted: id) failed: \(error)")
    }

    /// Puts `listing`, the person's, among their listings: in its place when it's there, first when it's new.
    func keepOwn(_ listing: Listing) {
        if let index = current.ownListings.firstIndex(where: { $0.id == listing.id }) {
            current.ownListings[index] = listing
        } else {
            current.ownListings.insert(listing, at: 0)
        }
        save(.ownListings)
    }

    // MARK: Helpers

    /// Moves the change `id` to `state` and publishes, while it's in `previous`.
    private func mark(_ id: ListingWrite.ID, as state: ListingWrite.State, from previous: ListingWrite.State) {
        guard let index = current.writes.firstIndex(where: { $0.id == id }), current.writes[index].state == previous
        else { return }
        current.writes[index].state = state
        publish()
    }

    /// Notes on the draft `id` that the backend refused it.
    private func refuse(_ id: ListingDraft.ID, with error: ListingsError) {
        guard let index = current.drafts.firstIndex(where: { $0.id == id }) else { return }
        current.drafts[index].refusal = error
        saveFile(of: current.drafts[index])
    }
}
