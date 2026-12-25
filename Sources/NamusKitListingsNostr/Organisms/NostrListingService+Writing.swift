import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitListings
import NamusKitNostr

extension NostrListingService {
    // MARK: Changing

    /// Keeps a photo's bytes on the first of the photo hosts, which keeps them under their hash, so sending the same
    /// bytes again keeps them once.
    ///
    /// - Throws: ``ListingsError/unsupported`` when the service has no photo hosts, and the host's refusal or the
    ///   connection's failure.
    public func upload(
        _ photo: Listing.Photo.Upload,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing.Photo {
        guard let photos, let host = photos.servers.first else { throw .unsupported }
        do throws(APIError) {
            let url = try await photos.upload(photo.data, contentType: photo.contentType, to: host, signedBy: signer)
            log.info("Uploaded a photo of \(photo.data.count) bytes")
            return Listing.Photo(id: photo.id, url: url)
        } catch {
            log.warning("Didn't upload a photo: \(error)")
            throw Self.error(error)
        }
    }

    /// Deletes the photo from the photo host its address is on; done when the host no longer has it.
    ///
    /// - Throws: ``ListingsError/unsupported`` when the service has no photo hosts, ``ListingsError/notFound`` for a
    ///   photo whose address isn't a blob on one of them, and the host's refusal or the connection's failure.
    public func deletePhoto(_ photo: Listing.Photo, key: ListingWrite.ID) async throws(ListingsError) {
        guard let photos else { throw .unsupported }
        guard let url = photo.url else { throw .notFound }
        do throws(APIError) {
            try await photos.delete(url, signedBy: signer)
            log.info("Deleted a photo")
        } catch {
            log.warning("Didn't delete a photo: \(error)")
            throw Self.error(error)
        }
    }

    /// Publishes a new live listing, dated now and expiring after the format's lifetime, under the address the key
    /// makes; in review when the app's relay holds it.
    ///
    /// - Throws: As ``ListingEventCodec/event(for:)`` checks the listing, and as the app's relay answers.
    public func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        if let event = signedChanges[key] {
            return try await publishListing(event, key: key)
        }
        let date = Self.second(of: now())
        let owner = signer.publicKey
        let listing = Listing(
            id: codec.listingID(for: key, by: owner),
            owner: ListingEventCodec.person(owner),
            categoryID: category,
            content: content,
            state: .live,
            postedDate: date,
            modificationDate: date,
            expirationDate: date.addingTimeInterval(codec.format.lifetime.timeInterval)
        )
        return try await publishListing(signed(codec.event(for: listing), key: key), key: key)
    }

    /// Publishes the listing with its new content, in the state its owner last published, dated after both that
    /// version and the revision the edit began from: the newest edit wins, and none is refused as late.
    ///
    /// - Throws: ``ListingsError/notFound`` when the relay has no such listing, ``ListingsError/notAllowed`` for
    ///   someone else's or one the lifecycle doesn't let its owner edit now, and as the app's relay answers.
    public func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        if let event = signedChanges[key] {
            return try await publishListing(event, key: key)
        }
        let current = try await own(id)
        let date = now()
        let lifecycle = configuration.lifecycle
        guard lifecycle.allows(.edit, from: current.listing.state(at: date, lifecycle: lifecycle)) else {
            throw .notAllowed
        }
        var listing = current.published
        listing.categoryID = category
        listing.content = content
        listing.modificationDate = Self.date(after: current.published, baseRevision: baseRevision, at: date)
        return try await publishListing(signed(codec.event(for: listing), key: key), key: key)
    }

    /// Publishes the listing after the owner's move: paused, live again, closed with how it closed (withdrawn when
    /// nil), or renewed for the format's lifetime from now. A sold listing, closed with a deal, goes as sold to every
    /// relay that took it and every relay listed now, and then its deletion goes to them all.
    ///
    /// - Throws: ``ListingsError/notFound`` when the relay has no such listing, ``ListingsError/notAllowed`` for
    ///   someone else's or a move the lifecycle doesn't allow now, ``ListingsError/unsupported`` for a submit or an
    ///   appeal, which go to moderators rather than relays, and as the app's relay answers; for a sale,
    ///   ``ListingsError/serverUnavailable`` while another relay that might take its deletion when it's sent again
    ///   hasn't.
    public func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        if let event = signedChanges[key] {
            return try await publishMove(event, key: key)
        }
        if move == .close, let address = codec.address(of: id), address.author == signer.publicKey,
           let ended = recordedEnding(of: address).flatMap({ codec.listing(from: $0) }), ended.state == .closed {
            try await sendDeletion(of: address)
            return ended
        }
        let current = try await own(id)
        let date = now()
        guard move != .edit, configuration.lifecycle.ownerMoves(for: current.listing, at: date).contains(move) else {
            throw .notAllowed
        }
        var listing = current.published
        switch move {
        case .pause:
            listing.state = .paused
        case .resume:
            listing.state = .live
        case .close:
            listing.state = .closed
            listing.closing = closing ?? Listing.Closing(outcome: .withdrawn, closedDate: date)
            if listing.closing?.outcome == .completed {
                let soldExpiry = Self.second(of: date).addingTimeInterval(codec.format.soldLifetime.timeInterval)
                listing.expirationDate = min(listing.expirationDate ?? soldExpiry, soldExpiry)
            }
        case .renew:
            listing.state = .live
            listing.expirationDate = Self.second(of: date).addingTimeInterval(codec.format.lifetime.timeInterval)
        default:
            throw .unsupported
        }
        listing.modificationDate = Self.date(after: current.published, baseRevision: nil, at: date)
        return try await publishMove(signed(codec.event(for: listing), key: key), key: key)
    }

    /// Deletes the listing with a NIP-09 deletion of its address and its latest version, sent to every relay that
    /// took it and every relay listed now, and, once the app's relay has taken it, deletes its photos from the photo
    /// host, each with an authorization of its own: done once each relay holds the deletion, or refused it for good
    /// if it isn't the app's, and each photo is gone.
    ///
    /// - Throws: ``ListingsError/notFound`` when the relay has no such listing, ``ListingsError/notAllowed`` for
    ///   someone else's or one the lifecycle doesn't let its owner delete now, as the app's relay answers,
    ///   ``ListingsError/serverUnavailable`` while another relay that might take the deletion when it's sent again
    ///   hasn't, and the photo host's failure while a photo is left. Sending the change again sends only what's
    ///   left.
    public func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        guard let address = codec.address(of: id) else { throw .notFound }
        guard address.author == signer.publicKey else { throw .notAllowed }
        if recordedEnding(of: address) != nil {
            try await sendDeletion(of: address)
            return
        }
        let current = try await own(id)
        guard configuration.lifecycle.canDelete(current.listing, at: now()) else { throw .notAllowed }
        try await end(address, after: current.event, deletingPhotos: current.published.content.photos)
    }

    // MARK: Working out changes

    /// Where a change's event goes besides the app's relay.
    enum Mirroring {
        /// To the mirror relays once the app's relay shows it: a listing.
        case onceShown
        /// With the app's relay, to the mirrors and every relay recorded for the listing: a sold listing, which every
        /// relay that may have it must show as sold.
        case everywhere
        /// Nowhere: the person's own list, which only the app's relay keeps.
        case never
    }

    /// The listing `id`, which must be the signer's: as it's read, as its owner last published it, and that event.
    func own(_ id: Listing.ID) async throws(ListingsError) -> Stored {
        guard let address = codec.address(of: id) else { throw .notFound }
        guard address.author == signer.publicKey else { throw .notAllowed }
        guard let current = try await current(id) else { throw .notFound }
        return current
    }

    /// `event` signed, and remembered as the change's, so the change sent again sends the same event. When another
    /// call with the same key signed one while this one waited, that one is the change's.
    func signed(_ event: UnsignedEvent, key: ListingWrite.ID) async throws(ListingsError) -> Event {
        let signed: Event
        do throws(SignerError) {
            signed = try await event.signed(by: signer)
        } catch .invalidAnswer {
            log.error("The signer signed another event than the change \(redacted: key.rawValue)")
            throw .unexpected
        } catch {
            log.error("The signer didn't sign the change \(redacted: key.rawValue)")
            throw .unexpected
        }
        if let earlier = signedChanges[key] {
            return earlier
        }
        signedChanges.remember(signed, for: key)
        return signed
    }

    /// Publishes a move's event, and gives the listing it publishes: a sold listing to every relay, then its deletion.
    func publishMove(_ event: Event, key: ListingWrite.ID) async throws(ListingsError) -> Listing {
        guard let listing = codec.listing(from: event), let address = event.address,
              listing.state == .closed, listing.closing?.outcome == .completed else {
            return try await publishListing(event, key: key)
        }
        if recordedEnding(of: address) == nil {
            _ = try await publish(event, key: key, mirroring: .everywhere)
            try await end(address, after: event, deletingPhotos: [])
        } else {
            try await sendDeletion(of: address)
        }
        return listing
    }

    /// Publishes a listing's event, and gives the listing it publishes: in review when the app's relay holds it.
    func publishListing(_ event: Event, key: ListingWrite.ID) async throws(ListingsError) -> Listing {
        let answer = try await publish(event, key: key, mirroring: .onceShown)
        guard var listing = codec.listing(from: event) else { throw .unexpected }
        if answer == .held {
            listing.state = .inReview
        }
        return listing
    }

    /// Publishes a listing's event to the app's relay, and the others as `mirroring` says, records the relays that may
    /// hold it, and gives the app's relay's answer. A refusal that won't pass when sent again forgets the change's
    /// event, so it's signed afresh.
    func publish(
        _ event: Event,
        key: ListingWrite.ID,
        mirroring: Mirroring
    ) async throws(ListingsError) -> RelayAnswer {
        let relay = configuration.relay
        var mirrors = configuration.mirrorRelays
        if mirroring == .everywhere, let address = event.address {
            mirrors.formUnion(recordedRelays(of: address).subtracting([relay]))
        }
        let publication = await relays.publish(event, to: mirroring == .everywhere ? mirrors.union([relay]) : [relay])
        let answer: RelayAnswer
        do throws(ListingsError) {
            answer = try RelayAnswer(publication, from: relay, heldPrefix: configuration.heldReasonPrefix)
        } catch {
            if !error.isRetryable {
                signedChanges.forget(key)
            }
            let outcome = publication.outcomes[relay].map(String.init(describing:))
                ?? (publication.deferred.contains(relay) ? "deferred for its health" : "not sent to it")
            log.warning("The relay didn't take the change \(redacted: key.rawValue): \(public: outcome), \(error)")
            throw error
        }
        let held = answer == .held ? ", held for review" : ""
        log.info("The relay took the change \(redacted: key.rawValue)\(public: held)")
        var took = Set(publication.outcomes.filter { $0.key != relay && $0.value.mayHoldEvent }.keys).union([relay])
        if mirroring == .onceShown, answer == .done, !mirrors.isEmpty {
            let copies = await relays.publish(event, to: mirrors).outcomes
            took.formUnion(copies.filter(\.value.mayHoldEvent).keys)
            let accepted = copies.values.filter(\.isAccepted).count
            log.info("\(accepted) of \(mirrors.count) mirror(s) took the change \(redacted: key.rawValue)")
        }
        if event.kind == codec.format.kind, let address = event.address {
            record(took, for: address)
        }
        return answer
    }

    /// `date` to the second below, as events date themselves.
    static func second(of date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    /// The date of a change to `published` made at `date` from `baseRevision`: a second after both when `date`
    /// isn't later, so the change's version is the newer.
    static func date(after published: Listing, baseRevision: String?, at date: Date) -> Date {
        var latest = second(of: published.modificationDate)
        if let base = baseRevision.flatMap(Int.init) {
            latest = max(latest, Date(timeIntervalSince1970: TimeInterval(base)))
        }
        return max(second(of: date), latest.addingTimeInterval(1))
    }

    /// What a photo host's failure means to the kit.
    static func error(_ error: APIError) -> ListingsError {
        switch error {
        case .invalidURL: return .notFound
        case .routeUnavailable, .connectionFailed, .cancelled: return .networkUnavailable
        case .timedOut: return .serverUnavailable
        case .responseTooLarge, .decodingFailed: return .malformed
        case .encodingFailed, .credentialUnavailable, .signingFailed: return .unexpected
        case .unacceptableStatus(let response, _):
            return Self.error(status: response.statusCode, retryAfter: error.retryAfter)
        }
    }

    /// What a photo host's refusal with `status` means to the kit.
    static func error(status: Int, retryAfter: Duration?) -> ListingsError {
        switch status {
        case 401: .unauthorized
        case 404: .notFound
        case 413: .limitReached
        case 429: .rateLimited(retryAfter: retryAfter)
        case 500...: .serverUnavailable
        default: .notAllowed
        }
    }
}
