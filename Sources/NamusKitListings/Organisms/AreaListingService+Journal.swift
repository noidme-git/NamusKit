import Foundation
import NamusKitCore
import NamusKitPlaces

// The journal: the listings posted or changed on this device, which the area no longer serves or doesn't yet.
extension AreaListingService {
    /// A change under way: its key, and how many data wipes had been made when it began, so that once a wipe comes
    /// after, it keeps nothing.
    struct Change: Sendable {
        /// The change's key.
        let key: ListingWrite.ID
        /// How many data wipes had been made when it began.
        let wipes: Int
    }

    /// A listing as this device last posted or changed it.
    struct JournalEntry: Codable, Sendable, Hashable {
        /// The text of the post's key at the listing's address.
        var key: String
        /// The listing as this device last knew it: live, in review, paused or closed, with its expiry.
        var listing: Listing
        /// The last change made to it here, whose answer `listing` is, so the change sent again gets it again.
        var lastWrite: ListingWrite.ID?
        /// The photos that an older version of the listing shows and `listing` doesn't, while the area may still serve
        /// that version: the one it took last, while it holds an edit for review or still serves a listing the
        /// marketplace rejected. They stay on the photo host until the area serves no older version, or the listing
        /// is deleted.
        var photosOfOlderVersions: Set<Listing.Photo.ID> = []
        /// The changes whose withdrawal of the post the area made while copies of it elsewhere, such as a mirror's,
        /// may take it only later: each, sent again, sends its withdrawal on to them, whatever changes came since.
        var withdrawalsUnderWay: Set<ListingWrite.ID> = []

        /// The photos the listing shows, with those an older version the area may still serve shows.
        var photosShown: Set<Listing.Photo.ID> {
            photosOfOlderVersions.union(listing.content.photos.map(\.id))
        }

        /// The post's key at the listing's address.
        var postKey: AreaPost<Listing>.Key {
            guard let key = AreaPost<Listing>.Key(rawValue: key) else {
                preconditionFailure("A journal entry keeps a key the area took.")
            }
            return key
        }

        /// Whether the area serves the listing at `date`, as this device last knew it: published, live or sold, and
        /// its post not yet expired, since an area never serves an expired post, whatever state the listing stays in.
        func isServed(at date: Date) -> Bool {
            let isSold = listing.state == .closed && listing.closing?.outcome == .completed
            let isPublished = listing.state == .live || isSold
            return isPublished && (listing.expirationDate.map { date < $0 } ?? true)
        }

        /// Whether the area may serve a version of the listing at `date`, as this device last knew it: one it serves,
        /// or an older one while it holds the listing for review, until the post expires. A listing paused or closed
        /// without a deal was withdrawn, so it serves none.
        func mayServeAVersion(at date: Date) -> Bool {
            let isHeld = listing.state == .inReview && (listing.expirationDate.map { date < $0 } ?? true)
            return isHeld || isServed(at: date)
        }
    }

    /// The journal's files: one for each listing, under the directory's "listings" folder, named by the listing's
    /// identifier in hex, each in the kit's one file format (``ListingFiles``).
    struct Journal: Sendable {
        let store: any FileStore
        let directory: String

        /// Every entry it holds that this kit reads: a file in a newer version is left as it is, and one that can't
        /// be read is removed.
        func entries() throws -> [JournalEntry] {
            try store.contentsOfDirectory(at: folder).compactMap { name in try entry(named: name) }
        }

        /// The entry of the listing `id`; nil when there's none.
        func entry(for id: Listing.ID) throws -> JournalEntry? {
            try entry(named: ListingFiles.name(for: id))
        }

        /// Keeps `entry`, replacing the listing's last one.
        func save(_ entry: JournalEntry) throws {
            try store.save(ListingFiles.encode(entry), to: path(of: ListingFiles.name(for: entry.listing.id)))
        }

        /// Forgets the listing `id`.
        func remove(_ id: Listing.ID) throws {
            try store.remove(path(of: ListingFiles.name(for: id)))
        }

        /// Forgets every listing: the whole directory goes.
        func removeAll() throws {
            try store.remove(directory)
        }

        /// The folder the entries are kept in.
        private var folder: String {
            "\(directory)/listings"
        }

        /// The path of the file `name` in the folder.
        private func path(of name: String) -> String {
            "\(folder)/\(name)"
        }

        /// The entry the file `name` holds; nil for none, a newer version, or one that can't be read or an older
        /// version kept that this one doesn't, which is removed.
        private func entry(named name: String) throws -> JournalEntry? {
            guard let bytes = try store.load(path(of: name)) else { return nil }
            switch ListingFiles.decode(JournalEntry.self, from: bytes) {
            case .value(let entry):
                return entry
            case .newer:
                return nil
            case .malformed, .retired:
                try store.remove(path(of: name))
                return nil
            }
        }
    }

    // MARK: Reading and keeping

    /// The journal's entry for `id`; nil when there's none or it can't be read, which is logged.
    func keptEntry(for id: Listing.ID) -> JournalEntry? {
        do {
            return try journal.entry(for: id)
        } catch {
            log.error("Couldn't read the journal: \(error)")
            return nil
        }
    }

    /// Every entry of the journal; none when it can't be read, which is logged.
    func keptEntries() -> [JournalEntry] {
        do {
            return try journal.entries()
        } catch {
            log.error("Couldn't read the journal: \(error)")
            return []
        }
    }

    /// Keeps `entry` in the journal as `change` left it, logging a failure: the change is made, so it stands. A change
    /// a data wipe came after keeps nothing.
    func keep(_ entry: JournalEntry, for change: Change) {
        guard change.wipes == wipeCount else {
            log.debug("A change answered after a data wipe: kept nothing")
            return
        }
        do {
            try journal.save(entry)
        } catch {
            log.error("Couldn't keep the listing \(redacted: entry.listing.id) in the journal: \(error)")
        }
    }

    /// The owner's listing as the area serves it, with what only this device knows of that version: who a sold thing
    /// went to, and its exact place, which the area holds only as its cell's centre. The journal's own version stands
    /// only when it's newer than the area's.
    func reconciled(_ served: Listing, with kept: JournalEntry?) -> Listing {
        guard let kept else { return served }
        guard kept.listing.modificationDate <= served.modificationDate else { return kept.listing }
        var served = served
        if let closing = kept.listing.closing, served.closing?.closedDate == closing.closedDate {
            served.closing = closing
        }
        if kept.listing.modificationDate == served.modificationDate {
            served.content.locality = kept.listing.content.locality
        }
        return served
    }

    /// Forgets `id` in the journal, logging a failure.
    func forget(_ id: Listing.ID) {
        do {
            try journal.remove(id)
        } catch {
            log.error("Couldn't forget the listing \(redacted: id) in the journal: \(error)")
        }
    }
}

// MARK: The data wipe

extension AreaListingService {
    /// Removes the journal: this device forgets every listing it posted or changed, though the area keeps serving
    /// those it serves. A change on its way keeps nothing once the area answers it. Safe to call again.
    ///
    /// - Throws: The store's error when the journal can't be removed, as before the device's first unlock; call it
    ///   again to remove it.
    public func removeAll() async throws {
        wipeCount += 1
        do {
            try journal.removeAll()
        } catch {
            log.error("Couldn't remove the journal: \(error)")
            throw error
        }
        log.notice("Removed the journal")
    }

    /// Adds the service's step to a data wipe, under the ID "listings.area:" and its journal's directory, in the wipe's
    /// ``DataWipe/Phase/erase`` phase: it removes the journal.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("listings.area:\(journal.directory)") { try await self.removeAll() })
        log.debug("Added the step that removes the journal to the registry")
    }
}

// MARK: Reading an entry

extension AreaListingService.JournalEntry {
    /// Reads an entry from `decoder`, one kept before entries kept the withdrawals under way too: it has none.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        listing = try container.decode(Listing.self, forKey: .listing)
        lastWrite = try container.decodeIfPresent(ListingWrite.ID.self, forKey: .lastWrite)
        photosOfOlderVersions = try container.decode(Set<Listing.Photo.ID>.self, forKey: .photosOfOlderVersions)
        withdrawalsUnderWay = try container.decodeIfPresent(
            Set<ListingWrite.ID>.self, forKey: .withdrawalsUnderWay
        ) ?? []
    }
}
