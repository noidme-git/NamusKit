import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr

extension NostrListingService {
    // MARK: Saved listings

    /// The listings the person saved, in the order they saved them: the addresses of the codec's listings in their
    /// private bookmark list on the app's relay, each dated as it was saved, or as its list when it carries no date.
    ///
    /// - Throws: ``ListingsError/malformed`` when the newest list doesn't open as the person's own, and the relay's
    ///   refusal of the read.
    public func savedListings() async throws(ListingsError) -> [SavedListing] {
        guard let saved = try await savedList() else { return [] }
        var seen: Set<Listing.ID> = []
        return saved.list.privateItems.compactMap { item in
            let tag = item.tag
            guard let id = listingID(in: tag), seen.insert(id).inserted else { return nil }
            let date = tag.values.count >= 3 ? TagText.date(seconds: tag.values[2]) : nil
            return SavedListing(listingID: id, savedDate: date ?? saved.date)
        }
    }

    /// Saves the listing in the person's private bookmark list, dated now, or unsaves it, and publishes the list to
    /// the app's relay, dated after the list it replaces. Saving one already saved keeps its date, and unsaving one
    /// that isn't saved changes nothing; neither publishes.
    ///
    /// - Throws: ``ListingsError/notFound`` for an identifier that isn't a listing's address in the codec's format;
    ///   ``ListingsError/malformed`` when the newest list doesn't open as the person's own, so it isn't replaced;
    ///   ``ListingsError/limitReached`` when the list would be too long to seal; and as the app's relay answers.
    public func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        if let event = signedChanges[key] {
            _ = try await publish(event, key: key, mirroring: .never)
            return
        }
        guard let address = codec.address(of: id) else { throw .notFound }
        await beginSavedListingChange()
        defer { endSavedListingChange() }
        let saved = try await savedList()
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
        _ = try await publish(signed(unsigned, key: key), key: key, mirroring: .never)
        log.info("\(public: isSaved ? "Saved" : "Unsaved") the listing \(redacted: id.rawValue)")
    }

    // MARK: Working out saved listings

    /// The newest bookmark list of the person's on the app's relay, opened, and its date; nil when there's none. A list
    /// whose private items another client sealed in a form the codec doesn't open counts as one that doesn't open.
    func savedList() async throws(ListingsError) -> (list: ListEvent, date: Date)? {
        let filter = Filter(authors: [signer.publicKey], kinds: [.bookmarks], limit: 1)
        let events = try await relays.events(matching: [filter], on: [configuration.relay]).filter(filter.matches)
        guard let newest = Self.newestFirst(events).first else { return nil }
        let list: ListEvent
        do {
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

    /// The listing an item of the list names: an `a` tag with the address of one of the codec's listings.
    private func listingID(in tag: Event.Tag) -> Listing.ID? {
        guard tag.name == "a", let id = tag.value.flatMap(Listing.ID.init(rawValue:)), codec.address(of: id) != nil
        else { return nil }
        return id
    }

    /// Waits until no other change to the saved listings is under way, then starts this one.
    private func beginSavedListingChange() async {
        guard isChangingSavedListings else {
            isChangingSavedListings = true
            return
        }
        await withCheckedContinuation { waitingSavedListingChanges.append($0) }
    }

    /// Ends a change to the saved listings, and lets the next waiting one start.
    private func endSavedListingChange() {
        if waitingSavedListingChanges.isEmpty {
            isChangingSavedListings = false
        } else {
            waitingSavedListingChanges.removeFirst().resume()
        }
    }
}
