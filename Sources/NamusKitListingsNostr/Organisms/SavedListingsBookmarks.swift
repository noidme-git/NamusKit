import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr

/// The listings a person saved, as their private bookmark list (NIP-51, kind 10003) on the app's relay: each listing's
/// address in an `a` tag, with the date it was saved as the tag's fourth field, sealed to their own key through the
/// signer, so the relay and everyone else see a list but not what's in it.
///
/// Each change reads the newest list and writes one dated after it, keeping what the list holds beside the kit's
/// listings, such as notes another app saved; a list that doesn't open, or that holds items another client sealed in a
/// form this kit can't open, is never replaced. Changes made at once take turns, so each reads the list the one before
/// it wrote. One list holds about 450 listings, as much as a NIP-44 payload seals; past that a save is
/// ``ListingsError/limitReached``. A change sent again with its key sends the same list, for its latest 256 changes,
/// so a relay that has it answers `duplicate:`; one the relay refused for good is signed afresh.
///
/// It writes under "listings-nostr.saved" by counts and codes, the listings it names redacted.
actor SavedListingsBookmarks: SavedListingsSync {
    /// How many changes' lists it remembers.
    static let maximumSignedChanges = 256

    let relays: any RelayService
    /// The app's relay, which keeps the list.
    let relay: URL
    let signer: any NostrSigner
    /// The format of the listings it saves, whose addresses alone it keeps.
    let codec: ListingEventCodec
    let now: @Sendable () -> Date
    let log: Log
    /// The list signed for each of the latest changes, so a change sent again sends the same list.
    var signedChanges = SignedChanges(capacity: SavedListingsBookmarks.maximumSignedChanges)
    /// Whether a change is under way: the others wait their turn, in order.
    var isChanging = false
    var waitingChanges: [CheckedContinuation<Void, Never>] = []

    init(
        relays: any RelayService,
        relay: URL,
        signer: any NostrSigner,
        codec: ListingEventCodec,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        self.relays = relays
        self.relay = relay
        self.signer = signer
        self.codec = codec
        self.now = now
        var log = log
        log.category = "listings-nostr.saved"
        self.log = log
    }

    /// The listings the person saved, in the order they saved them: the addresses of the codec's listings in their
    /// newest list, each dated as it was saved, or as its list when it carries no date.
    ///
    /// - Throws: ``ListingsError/malformed`` when the newest list doesn't open as the person's own, and
    ///   ``ListingsError/networkUnavailable`` when the relay doesn't answer.
    func savedListings() async throws(ListingsError) -> [SavedListing] {
        guard let saved = try await newestList() else { return [] }
        var seen: Set<Listing.ID> = []
        return saved.list.privateItems.compactMap { item in
            let tag = item.tag
            guard let id = listingID(in: tag), seen.insert(id).inserted else { return nil }
            let date = tag.values.count >= 3 ? TagText.date(seconds: tag.values[2]) : nil
            return SavedListing(listingID: id, savedDate: date ?? saved.date)
        }
    }

    /// Saves the listing in the person's list, dated now, or unsaves it, and publishes the list to the app's relay,
    /// dated after the list it replaces. Saving one already saved keeps its date, and unsaving one that isn't saved
    /// changes nothing; neither publishes.
    ///
    /// - Throws: ``ListingsError/notFound`` for an identifier that isn't a listing's address in the codec's format;
    ///   ``ListingsError/malformed`` when the newest list doesn't open as the person's own, so it isn't replaced;
    ///   ``ListingsError/limitReached`` when the list would be too long to seal; and as the relay answers.
    func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        if let event = signedChanges[key] {
            try await publish(event, key: key)
            return
        }
        guard let address = codec.address(of: id) else { throw .notFound }
        await beginChange()
        defer { endChange() }
        let saved = try await newestList()
        var list = saved?.list ?? ListEvent(kind: .bookmarks)
        guard list.privateItems.contains(where: { listingID(in: $0.tag) == id }) != isSaved else {
            log.debug("The listing \(redacted: id.rawValue) is already \(public: isSaved ? "saved" : "not saved")")
            return
        }
        let date = max(Self.second(of: now()), (saved?.date ?? .distantPast).addingTimeInterval(1))
        if isSaved {
            list.privateItems.append(ListEvent.Item(Event.Tag("a", [address.tagValue, "", TagText.seconds(date)])))
        } else {
            list.privateItems.removeAll { listingID(in: $0.tag) == id }
        }
        let unsigned: UnsignedEvent
        do throws(SignerError) {
            unsigned = try await list.unsigned(sealedBy: signer, createdAt: date)
        } catch .malformed(.invalidPlaintextLength) {
            log.warning("The saved listings are too many to seal in one list")
            throw .limitReached
        } catch {
            log.error("The signer didn't seal the saved listings: \(error)")
            throw .unexpected
        }
        try await publish(signed(unsigned, key: key), key: key)
        log.info("\(public: isSaved ? "Saved" : "Unsaved") the listing \(redacted: id.rawValue)")
    }

    // MARK: Reading and writing the list

    /// The person's newest list on the app's relay, opened, and its date; nil when there's none. A list holding items
    /// another client sealed in a form this kit doesn't open counts as one that doesn't open.
    private func newestList() async throws(ListingsError) -> (list: ListEvent, date: Date)? {
        let filter = Filter(authors: [signer.publicKey], kinds: [.bookmarks], limit: 1)
        let page: FetchPage
        do throws(NostrError) {
            page = try await relays.fetch([filter], on: [relay], pageSize: 1, after: nil)
        } catch {
            log.warning("Couldn't read the saved listings: \(error)")
            throw .networkUnavailable
        }
        guard let newest = page.events.filter(filter.matches).first else { return nil }
        let list: ListEvent
        do throws(SignerError) {
            list = try await ListEvent(opening: newest, with: signer)
        } catch {
            log.error("The saved listings' list doesn't open, so it's left as it is: \(error)")
            throw .malformed
        }
        guard list.unreadablePrivateContent == nil else {
            log.error("The saved listings are sealed in a form this kit can't open, so they're left as they are")
            throw .malformed
        }
        return (list, newest.createdAt)
    }

    /// `event` signed, and remembered as the change's, so the change sent again sends the same list. When another
    /// call with the same key signed one while this one waited, that one is the change's.
    private func signed(_ event: UnsignedEvent, key: ListingWrite.ID) async throws(ListingsError) -> Event {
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

    /// Publishes the list `event` to the app's relay, whose answer decides the change. A refusal that won't pass when
    /// sent again forgets the change's list, so it's signed afresh.
    private func publish(_ event: Event, key: ListingWrite.ID) async throws(ListingsError) {
        let plan = PublishPlan(relays: [relay], acceptance: .these([relay]), priority: .high)
        let result = await relays.publish(event, plan: plan)
        guard let error = Self.error(of: result, at: relay) else {
            log.debug("The relay took the change \(redacted: key.rawValue)")
            return
        }
        if !error.isRetryable {
            signedChanges.forget(key)
        }
        log.warning("The relay didn't take the change \(redacted: key.rawValue): \(public: result.verdict), \(error)")
        throw error
    }

    /// What the app's relay's answer to a list means: nil when it keeps the list. A retry is rate-limited as the pool
    /// reads it, its ``PublishResult/rateLimit``, a pause on the relay's writes among it; else a relay that couldn't be
    /// reached, or isn't there, is unavailable as the network, and one that answered as the server.
    static func error(of result: PublishResult, at relay: URL) -> ListingsError? {
        switch result.verdict {
        case .accepted, .held:
            return nil
        case .retry:
            if let rateLimit = result.rateLimit {
                return .rateLimited(retryAfter: rateLimit.retryAfter)
            }
            switch result.outcomes[relay] {
            case .failed?, nil:
                return .networkUnavailable
            default:
                return .serverUnavailable
            }
        case .refused(let reason):
            if reason.ruleRef?.isLimitReached == true {
                return .limitReached
            }
            return reason.meaning(held: nil) == .needsLogin ? .unauthorized : .notAllowed
        case .refusedLocally(.tooLarge):
            return .limitReached
        case .refusedLocally, .remake:
            return .notAllowed
        }
    }

    /// The listing an item of the list names: an `a` tag with the address of one of the codec's listings.
    private func listingID(in tag: Event.Tag) -> Listing.ID? {
        guard tag.name == "a", let id = tag.value.flatMap(Listing.ID.init(rawValue:)), codec.address(of: id) != nil
        else { return nil }
        return id
    }

    /// `date` to the second below, as events date themselves.
    private static func second(of date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    /// Waits until no other change is under way, then starts this one.
    private func beginChange() async {
        guard isChanging else {
            isChanging = true
            return
        }
        await withCheckedContinuation { waitingChanges.append($0) }
    }

    /// Ends a change, and lets the next waiting one start.
    private func endChange() {
        if waitingChanges.isEmpty {
            isChanging = false
        } else {
            waitingChanges.removeFirst().resume()
        }
    }
}
