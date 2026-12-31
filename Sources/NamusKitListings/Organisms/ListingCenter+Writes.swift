import Foundation
import NamusKitCore
import NamusKitSync

// Changes to the backend: checked, then queued in the outbox, or kept back while they wait for photos to upload.
extension ListingCenter {
    /// How many applied changes the centre remembers, for ``outcome(of:)`` asked after the change was done.
    static let rememberedWriteCount = 256

    // MARK: Listings

    /// Makes an owner's move on one of the person's listings, such as pausing or closing it.
    ///
    /// - Parameters:
    ///   - move: The move; any the owner makes but ``Listing/Move/edit``, which goes through a draft.
    ///   - id: The listing.
    ///   - closing: How it closed, for ``Listing/Move/close``; ignored for any other move.
    /// - Returns: The change's key, for ``outcome(of:)`` and ``cancel(_:)``.
    /// - Throws: ``ListingsError/notFound`` for a listing that isn't the person's, and ``ListingsError/notAllowed`` for
    ///   a move its state doesn't allow once the moves on their way land.
    public func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing? = nil
    ) async throws(ListingsError) -> ListingWrite.ID {
        guard current.ownListings.contains(where: { $0.id == id }) else { throw .notFound }
        guard move != .edit, ownerMoves(for: id).contains(move) else { throw .notAllowed }
        return try await enqueue(.move(move, id, closing: move == .close ? closing : nil))
    }

    /// Deletes one of the person's listings.
    ///
    /// - Returns: The change's key.
    /// - Throws: ``ListingsError/notFound`` for a listing that isn't the person's, and ``ListingsError/notAllowed`` in
    ///   a state the lifecycle doesn't let it be deleted from.
    public func delete(_ id: Listing.ID) async throws(ListingsError) -> ListingWrite.ID {
        guard let listing = current.ownListings.first(where: { $0.id == id }) else { throw .notFound }
        let states = expectedStates(of: listing, at: now())
        guard states.contains(where: policy.lifecycle.deletableStates.contains) else { throw .notAllowed }
        return try await enqueue(.delete(id))
    }

    /// The moves the owner may make on one of their listings now, once the moves on their way land, in the order
    /// ``Listing/Move`` lists them; none for a listing that isn't theirs. Appeal is among them only while the latest
    /// decision's appeal is open.
    public func ownerMoves(for id: Listing.ID) -> [Listing.Move] {
        guard let listing = current.ownListings.first(where: { $0.id == id }) else { return [] }
        let date = now()
        let isAppealOpen = listing.moderation?.decision.appeal?.isOpen(at: date) ?? false
        let states = expectedStates(of: listing, at: date)
        return Listing.Move.allCases.filter { move in
            move.mover == .owner && (move != .appeal || isAppealOpen)
                && states.contains { policy.lifecycle.allows(move, from: $0) }
        }
    }

    /// Queues no report: a listing is reported through NamusKitModeration's report desk now, as an item with
    /// ``Listing/reportSubject``.
    ///
    /// - Throws: ``ListingsError/unsupported``, always.
    @available(*, deprecated, message: "Use NamusKitModeration's ReportDesk.file(_:) on Listing.reportSubject instead.")
    public func report(_ report: ListingReport) async throws(ListingsError) -> ListingWrite.ID {
        log.notice("Asked to report a listing through the centre: reports go through a report desk, so none is queued")
        throw .unsupported
    }

    // MARK: Changes

    /// How a change ended: ``ListingWrite/State/applied`` or ``ListingWrite/State/failed(_:)``, once it has.
    ///
    /// - Returns: How it ended; nil for a change the centre doesn't know, such as one cancelled, or when the waiting
    ///   task is cancelled first.
    public func outcome(of id: ListingWrite.ID) async -> ListingWrite.State? {
        for await _ in broadcast.makeStream() {
            switch progress(of: id) {
            case .onItsWay: continue
            case .ended(let state): return state
            case .unknown: return nil
            }
        }
        if case .ended(let state) = progress(of: id) {
            return state
        }
        return nil
    }

    /// Sends at once the changes waiting for the backend, as when the network returns or the person signs in again.
    public func retry() async {
        log.info("Trying the changes on their way at once")
        await outbox.retry()
    }

    /// Takes back a change: one on its way that the backend may not have yet, or one it refused.
    ///
    /// - Returns: Whether it was taken back: false once the backend may have it, when its answer is awaited and
    ///   applied as usual, for a photo's upload that a change on its way waits for, and for a change the centre
    ///   doesn't know.
    public func cancel(_ id: ListingWrite.ID) async -> Bool {
        guard let write = current.writes.first(where: { $0.id == id }) else { return false }
        if case .uploadPhoto(let photoID) = write.request,
           current.writes.contains(where: { $0.isOnItsWay && $0.request.waitsForUpload(of: photoID) }) {
            return false
        }
        if write.isOnItsWay {
            let destination = write.target.destination
            guard !transport.isHolding(id) else { return false }
            switch await outbox.state(of: id.rawValue, to: destination) {
            case nil, .queued?, .sending?: break
            default: return false
            }
            guard !transport.isHolding(id), current.writes.contains(where: { $0.id == id }) else { return false }
            await outbox.cancel(id.rawValue, to: destination)
        }
        forget(id)
        publish()
        removeUnusedPhotos()
        log.info("Took back the \(public: write.request.kindName) \(redacted: id)")
        await sendWritesNoLongerWaiting()
        return true
    }

    // MARK: Queuing

    /// Queues `request` as a new change, replacing a refused one about the same thing, and keeps it for the next
    /// launch. A change that waits for photos to upload is kept back from the outbox until they have.
    ///
    /// - Parameter expirationDate: When the change stops being worth making; nil for the policy's lifetime alone.
    /// - Returns: The change's key.
    func enqueue(_ request: ListingWrite.Request, expirationDate: Date? = nil) async throws(ListingsError)
        -> ListingWrite.ID {
        let write = ListingWrite(request: request, creationDate: now())
        let outboxItem = try item(for: write, expirationDate: expirationDate)
        for refused in current.writes where refused.target == write.target && !refused.isOnItsWay {
            forget(refused.id)
        }
        current.writes.append(write)
        saveFile(of: write)
        publish()
        log.info("Queued the \(public: request.kindName) \(redacted: write.id)")
        if writesWaitingForUploads().contains(write.id) {
            keptBack.insert(write.id)
            log.info("The \(public: request.kindName) \(redacted: write.id) waits for its photos to upload")
        } else {
            await outbox.add(outboxItem)
        }
        return write.id
    }

    /// Hands the outbox `write`, or fails it when it can't be written.
    func send(_ write: ListingWrite) async {
        guard let outboxItem = try? item(for: write, expirationDate: expirationDate(for: write.request)) else {
            fail(write.id, with: .malformed)
            return
        }
        await outbox.add(outboxItem)
    }

    /// The states `listing` may be in at `date` once the moves on their way land.
    func expectedStates(of listing: Listing, at date: Date) -> Set<Listing.State> {
        var states: Set<Listing.State> = [listing.state(at: date, lifecycle: policy.lifecycle)]
        for write in current.writes where write.isOnItsWay {
            guard case .move(let move, let id, _) = write.request, id == listing.id else { continue }
            let next = states.reduce(into: Set<Listing.State>()) { next, state in
                next.formUnion(policy.lifecycle.states(after: move, from: state))
            }
            if !next.isEmpty {
                states = next
            }
        }
        return states
    }

    /// Hands the outbox again the changes a start read: one it doesn't hold is added again, unless it waits for
    /// photos to upload, and one it holds as accepted, whose answer was lost, is sent again, so the backend answers
    /// it again under its key. One past the policy's lifetime fails as expired.
    func sendAgain(_ writes: [ListingWrite]) async {
        let date = now()
        for write in writes where write.isOnItsWay {
            if write.creationDate.addingTimeInterval(policy.writeLifetime.timeInterval) <= date {
                fail(write.id, with: .expired)
                continue
            }
            if writesWaitingForUploads().contains(write.id) {
                keptBack.insert(write.id)
                continue
            }
            let destination = write.target.destination
            switch await outbox.state(of: write.id.rawValue, to: destination) {
            case nil:
                await send(write)
            case .accepted?:
                await outbox.resend(to: destination)
            default:
                break
            }
        }
    }

    // MARK: Helpers

    /// Where a change is, for ``outcome(of:)``.
    private enum Progress {
        case onItsWay
        case ended(ListingWrite.State)
        case unknown
    }

    private func progress(of id: ListingWrite.ID) -> Progress {
        if let write = current.writes.first(where: { $0.id == id }) {
            return write.isOnItsWay ? .onItsWay : .ended(write.state)
        }
        return appliedWrites.contains(id) ? .ended(.applied) : .unknown
    }

    /// Drops the change `id` and its file.
    func forget(_ id: ListingWrite.ID) {
        current.writes.removeAll { $0.id == id }
        removeFile(of: id, in: .writes)
    }

    /// The outbox's item for `write`.
    ///
    /// - Throws: ``ListingsError/malformed`` when the request can't be written.
    private func item(for write: ListingWrite, expirationDate: Date?) throws(ListingsError) -> Outbox.Item {
        guard let payload = try? ListingFiles.encode(write.request) else { throw .malformed }
        return Outbox.Item(
            id: write.id.rawValue,
            destination: write.target.destination,
            payload: payload,
            priority: write.request.priority,
            expirationDate: expirationDate
        )
    }

    /// When a change with `request` stops being worth making: an answer to an offer once the offer lapses.
    private func expirationDate(for request: ListingWrite.Request) -> Date? {
        guard case .offer(.respond(let id, _)) = request else { return nil }
        return current.offers.first { $0.id == id }?.expirationDate
    }
}

extension ListingWrite.Target {
    /// The outbox destination of the changes about the target, so they go one at a time, in the order they were made.
    var destination: String {
        switch self {
        case .draft(let id): "draft:\(id.rawValue)"
        case .listing(let id): "listing:\(id.rawValue)"
        case .offer(let id): "offer:\(id.rawValue)"
        case .savedSearch(let id): "search:\(id.rawValue)"
        case .report(let id): "report:\(id.rawValue)"
        case .photo(let id): "photo:\(id.rawValue)"
        }
    }
}

extension ListingWrite.Request {
    /// How urgent the change is: what the person waits for first, and noting a search viewed and deleting a photo
    /// nothing shows last.
    var priority: Outbox.Priority {
        switch self {
        case .viewSearch, .deletePhoto: .low
        default: .high
        }
    }
}
