import Foundation
import NamusKitCore
import NamusKitSync
import Synchronization

/// The way a ``ListingCenter``'s outbox carries its writes: each item is a ``ListingWrite/Request``, which it makes as
/// a call to the ``ListingService``, under the write's key, uploading a new listing's photos first.
///
/// It keeps what it accepts, as the backend does, and tells the centre through its ``Event`` stream when a call starts
/// and what the backend answered, so the centre applies the answer and the outbox only sends. A backend's answer comes
/// back to the outbox as:
///
/// - done: `.accepted`;
/// - ``ListingsError/unsupported`` for a saved search or a saved listing: `.accepted`, since the backend keeps none,
///   and the centre keeps the change on the device alone;
/// - ``ListingsError/rateLimited(retryAfter:)``: `.rateLimited(retryAfter:)`;
/// - ``ListingsError/networkUnavailable``, ``ListingsError/serverUnavailable`` and ``ListingsError/unauthorized``:
///   `.unavailable`, so the write waits for the backoff or a retry;
/// - any other error: `.refused`, so the write fails.
///
/// It logs each send under "listings.writes": the request's kind, the write's identifier, redacted, and the outcome.
final class ServiceTransport: Outbox.Transport {
    /// What happened to a write the outbox handed over.
    enum Event: Sendable {
        /// The call for the write started.
        case started(ListingWrite.ID)
        /// The backend answered the write, which went to `destination`.
        case answered(ListingWrite.ID, destination: String, Result<Answer, ListingsError>)
    }

    /// What the backend did, with all the centre needs to apply it.
    enum Answer: Sendable, Hashable {
        /// It published a listing from the draft.
        case created(Listing, draft: ListingDraft.ID)
        /// It changed a listing as the draft says.
        case updated(Listing, draft: ListingDraft.ID)
        /// It made an owner's move on a listing.
        case moved(Listing)
        /// It deleted a listing.
        case deleted(Listing.ID)
        /// It took a step of an offer.
        case offer(ListingOffer)
        /// It saved a search, or noted it viewed.
        case savedSearch(SavedSearch)
        /// It deleted a saved search.
        case deletedSearch(SavedSearch.ID)
        /// It keeps no saved searches, so the device notes alone that the person looked at one's results at a date.
        case viewedSearch(SavedSearch.ID, date: Date)
        /// It took a report.
        case reported
        /// It saved a listing among the person's saved listings, or unsaved it; or it keeps no saved listings, so
        /// the device keeps them alone.
        case savedListing(Listing.ID, isSaved: Bool)
    }

    let service: any ListingService
    let files: ListingFiles
    let log: Log
    private let continuation: AsyncStream<Event>.Continuation
    /// The writes whose call is under way, or whose answer the centre hasn't taken yet.
    private let inHand = Mutex<Set<ListingWrite.ID>>([])

    /// Creates a transport, and the stream it tells its events on.
    ///
    /// - Parameters:
    ///   - service: The backend the calls go to.
    ///   - files: Where a new listing's photos wait to be uploaded.
    ///   - log: Where each send is written, under "listings.writes".
    static func make(
        service: any ListingService,
        files: ListingFiles,
        log: Log
    ) -> (ServiceTransport, AsyncStream<Event>) {
        let (events, continuation) = AsyncStream.makeStream(of: Event.self)
        var log = log
        log.category = "listings.writes"
        return (ServiceTransport(service: service, files: files, log: log, continuation: continuation), events)
    }

    private init(
        service: any ListingService,
        files: ListingFiles,
        log: Log,
        continuation: AsyncStream<Event>.Continuation
    ) {
        self.service = service
        self.files = files
        self.log = log
        self.continuation = continuation
    }

    deinit {
        continuation.finish()
    }

    /// Whether the write's call is under way, or its answer waits for the centre: the backend may have it.
    func isHolding(_ id: ListingWrite.ID) -> Bool {
        inHand.withLock { $0.contains(id) }
    }

    /// Lets go of a write whose answer the centre has taken.
    func letGo(_ id: ListingWrite.ID) {
        inHand.withLock { _ = $0.remove(id) }
    }

    func canCarry(_ item: Outbox.Item) async -> Bool {
        true
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        guard let id = ListingWrite.ID(rawValue: item.id) else {
            log.error("Couldn't read a write's identifier: refused")
            return .refused
        }
        guard case .value(let request) = ListingFiles.decode(ListingWrite.Request.self, from: item.payload) else {
            log.error("Couldn't read the write \(redacted: id): refused")
            continuation.yield(.answered(id, destination: item.destination, .failure(.malformed)))
            return .refused
        }
        inHand.withLock { _ = $0.insert(id) }
        continuation.yield(.started(id))
        do {
            let done = try await answer(to: request, key: id)
            log.info("Sent the \(public: request.kindName) \(redacted: id): done")
            continuation.yield(.answered(id, destination: item.destination, .success(done)))
            return .accepted
        } catch let error as ListingsError {
            return outcome(of: error, for: request, id: id, destination: item.destination)
        } catch {
            log.error("Couldn't read the photos of the \(public: request.kindName) \(redacted: id): \(error)")
            letGo(id)
            return .unavailable
        }
    }

    // MARK: Helpers

    /// What the outbox does after the backend answered `request` with `error`, told to the centre when it's final.
    private func outcome(
        of error: ListingsError,
        for request: ListingWrite.Request,
        id: ListingWrite.ID,
        destination: String
    ) -> Outbox.SendOutcome {
        switch error {
        case .rateLimited(let retryAfter):
            log.warning("Sent the \(public: request.kindName) \(redacted: id): \(error), so it waits")
            letGo(id)
            return .rateLimited(retryAfter: retryAfter)
        case .networkUnavailable, .serverUnavailable, .unauthorized:
            log.warning("Sent the \(public: request.kindName) \(redacted: id): \(error), so it's tried again")
            letGo(id)
            return .unavailable
        default:
            log.warning("Sent the \(public: request.kindName) \(redacted: id): refused, \(error)")
            continuation.yield(.answered(id, destination: destination, .failure(error)))
            return .refused
        }
    }

    /// Makes `request`'s call under `key`.
    private func perform(_ request: ListingWrite.Request, key: ListingWrite.ID) async throws -> Answer {
        switch request {
        case .create(let draft, let category, let content):
            let content = try await uploadingPhotos(of: content, key: key)
            return .created(try await service.create(in: category, content, key: key), draft: draft)
        case .update(let id, let category, let content, let baseRevision, let draft):
            let content = try await uploadingPhotos(of: content, key: key)
            let listing = try await service.update(id, in: category, to: content, baseRevision: baseRevision, key: key)
            return .updated(listing, draft: draft)
        case .move(let move, let id, let closing):
            return .moved(try await service.apply(move, to: id, closing: closing, key: key))
        case .delete(let id):
            try await service.delete(id, key: key)
            return .deleted(id)
        case .offer(let step):
            return .offer(try await service.send(step, key: key))
        case .saveSearch(let search):
            return .savedSearch(try await service.save(search, key: key))
        case .deleteSearch(let id):
            try await service.deleteSearch(id, key: key)
            return .deletedSearch(id)
        case .viewSearch(let id, let date):
            return .savedSearch(try await service.markViewed(id, at: date, key: key))
        case .report(let report):
            try await service.report(report, key: key)
            return .reported
        case .setSaved(let isSaved, let id):
            try await service.setSaved(isSaved, for: id, key: key)
            return .savedListing(id, isSaved: isSaved)
        }
    }

    /// What the backend answers `request` under `key`, or, when it keeps none of the saved searches or listings the
    /// request changes, answering ``ListingsError/unsupported``, the change the device keeps alone.
    private func answer(to request: ListingWrite.Request, key: ListingWrite.ID) async throws -> Answer {
        do {
            return try await perform(request, key: key)
        } catch ListingsError.unsupported {
            guard let kept = request.keptOnDevice else { throw ListingsError.unsupported }
            log.debug("The backend keeps no \(public: request.kindName): it's kept on the device")
            return kept
        }
    }

    /// `content` with each photo only on this device uploaded first, each under a key of its own made from the
    /// write's, `"<write>/<photo>"`, so sending the write again uploads each photo once.
    ///
    /// - Throws: ``ListingsError/notFound`` for a photo whose bytes are gone, and the store's error when they can't be
    ///   read now.
    private func uploadingPhotos(of content: ListingContent, key: ListingWrite.ID) async throws -> ListingContent {
        var content = content
        for index in content.photos.indices where content.photos[index].url == nil {
            let photo = content.photos[index]
            guard case .value(let stored)? = try files.loadPhoto(named: ListingFiles.name(for: photo.id)) else {
                throw ListingsError.notFound
            }
            guard let photoKey = ListingWrite.ID(rawValue: "\(key.rawValue)/\(photo.id.rawValue)") else {
                throw ListingsError.malformed
            }
            let upload = Listing.Photo.Upload(id: photo.id, data: stored.data, contentType: stored.contentType)
            let uploaded = try await service.upload(upload, key: photoKey)
            content.photos[index] = Listing.Photo(id: photo.id, url: uploaded.url, caption: photo.caption)
        }
        return content
    }
}

extension ListingWrite.Request {
    /// What the device keeps alone of the request when the backend keeps no saved searches or listings; nil for a
    /// request only the backend answers.
    var keptOnDevice: ServiceTransport.Answer? {
        switch self {
        case .saveSearch(let search): .savedSearch(search)
        case .deleteSearch(let id): .deletedSearch(id)
        case .viewSearch(let id, let date): .viewedSearch(id, date: date)
        case .setSaved(let isSaved, let id): .savedListing(id, isSaved: isSaved)
        default: nil
        }
    }

    /// The request's kind, for logs: never what it carries.
    var kindName: String {
        switch self {
        case .create: "create"
        case .update: "update"
        case .move(let move, _, _): "move \(move.rawValue)"
        case .delete: "delete"
        case .offer(.make): "offer"
        case .offer(.respond(_, let response)): "offer \(response.kind.rawValue)"
        case .saveSearch: "saved search"
        case .deleteSearch: "saved search delete"
        case .viewSearch: "saved search view"
        case .report: "report"
        case .setSaved(true, _): "saved listing"
        case .setSaved(false, _): "saved listing remove"
        }
    }
}
