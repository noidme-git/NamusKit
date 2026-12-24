import Foundation
import NamusKitCore
import NamusKitPlaces

// The journal: the listings posted or changed on this device, which the area no longer serves or doesn't yet.
extension AreaListingService {
    /// A listing as this device last posted or changed it.
    struct JournalEntry: Codable, Sendable, Hashable {
        /// The text of the post's key at the listing's address.
        var key: String
        /// The listing as this device last knew it: live, in review, paused or closed, with its expiry.
        var listing: Listing
        /// The last change made to it here, whose answer `listing` is, so the change sent again gets it again.
        var lastWrite: ListingWrite.ID?

        /// The post's key at the listing's address.
        var postKey: AreaPost<Listing>.Key {
            guard let key = AreaPost<Listing>.Key(rawValue: key) else {
                preconditionFailure("A journal entry keeps a key the area took.")
            }
            return key
        }

        /// Whether the area serves the listing at `date`, as this device last knew it: live, or sold, until it
        /// expires.
        func isServed(at date: Date) -> Bool {
            let state = listing.state(at: date)
            return state == .live || (state == .closed && listing.closing?.outcome == .completed)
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

        /// The folder the entries are kept in.
        private var folder: String {
            "\(directory)/listings"
        }

        /// The path of the file `name` in the folder.
        private func path(of name: String) -> String {
            "\(folder)/\(name)"
        }

        /// The entry the file `name` holds; nil for none, a newer version or one that can't be read, which is removed.
        private func entry(named name: String) throws -> JournalEntry? {
            guard let bytes = try store.load(path(of: name)) else { return nil }
            switch ListingFiles.decode(JournalEntry.self, from: bytes) {
            case .value(let entry):
                return entry
            case .newer:
                return nil
            case .malformed:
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

    /// Keeps `entry` in the journal, logging a failure: the change it records is made, so it stands.
    func keep(_ entry: JournalEntry) {
        do {
            try journal.save(entry)
        } catch {
            log.error("Couldn't keep the listing \(redacted: entry.listing.id) in the journal: \(error)")
        }
    }

    /// The owner's listing as the area serves it, with what only this device knows of that version: who a sold thing
    /// went to. The journal's own version stands only when it's newer than the area's.
    func reconciled(_ served: Listing, with kept: JournalEntry?) -> Listing {
        guard let kept else { return served }
        guard kept.listing.modificationDate <= served.modificationDate else { return kept.listing }
        var served = served
        if let closing = kept.listing.closing, served.closing?.closedDate == closing.closedDate {
            served.closing = closing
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
