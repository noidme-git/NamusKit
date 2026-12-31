import Foundation
import NamusKitCore

// Reading and writing the centre's files, and logging what each file held.
extension ListingCenter {
    /// What a start read from the files.
    struct Kept {
        /// The snapshot the files hold, with the changes on their way waiting to be sent.
        var snapshot = ListingsSnapshot.empty
        /// The listings saved as the backend confirmed them, or as the device keeps them.
        var savedListings: [SavedListing] = []
        /// What each saved search alerted.
        var alertRecords: [SavedSearch.ID: AlertRecord] = [:]
        /// The files left as they are.
        var heldBack = HeldBack()
    }

    /// The files left as they are because they're in a newer version than this kit reads.
    struct HeldBack: Hashable {
        /// The cache files the centre doesn't write over in this run.
        var cacheFiles: Set<ListingFiles.CacheFile> = []
        /// Whether a draft or a change was left as it is, whose photos the centre can't tell, so it removes none.
        var keepsEveryPhoto = false
    }

    /// Reads every file the centre keeps: each cache part, the drafts and the changes on their way. A file in a newer
    /// version is left as it is, and one that can't be read is removed, as is a report version 1 queued.
    ///
    /// - Throws: The store's error when a file can't be read now.
    func loadKept() throws -> Kept {
        var kept = Kept()
        if let part = try cached(CategoryTree.self, .categories, heldBack: &kept.heldBack) {
            kept.snapshot.categories = part.value
            kept.snapshot.refreshDates[.categories] = part.refreshDate
        }
        try load(\.packages, from: .packages, into: &kept)
        try load(\.ownListings, from: .ownListings, into: &kept)
        try load(\.offers, from: .offers, into: &kept)
        try load(\.savedSearches, from: .savedSearches, into: &kept)
        try load(\.allowances, from: .allowances, into: &kept)
        if let part = try cached(ListingFiles.SavedSet.self, .savedListings, heldBack: &kept.heldBack) {
            kept.savedListings = part.value.listings
            kept.snapshot.missingListings = Set(part.value.missingIDs)
            kept.snapshot.refreshDates[.savedListings] = part.refreshDate
        }
        kept.snapshot.viewedListings = try cached([Listing].self, .viewed, heldBack: &kept.heldBack)?.value ?? []
        kept.alertRecords = try cached(
            [SavedSearch.ID: AlertRecord].self, .savedSearchAlerts, heldBack: &kept.heldBack
        )?.value ?? [:]
        kept.snapshot.drafts = try records(ListingDraft.self, in: .drafts, heldBack: &kept.heldBack)
            .sorted { $0.modificationDate > $1.modificationDate }
        kept.snapshot.writes = try records(ListingWrite.self, in: .writes, heldBack: &kept.heldBack)
            .filter { $0.state != .applied }
            .map { write in
                var write = write
                write.state = write.state == .sending ? .waiting : write.state
                return write
            }
            .sorted { $0.creationDate < $1.creationDate }
        return kept
    }

    /// Reads the cached `part` into the snapshot `kept` holds, with its refresh date.
    private func load<Value: Codable>(
        _ keyPath: WritableKeyPath<ListingsSnapshot, Value>,
        from part: ListingsSnapshot.Part,
        into kept: inout Kept
    ) throws {
        let file = ListingFiles.CacheFile(part)
        guard let cached = try cached(Value.self, file, heldBack: &kept.heldBack) else { return }
        kept.snapshot[keyPath: keyPath] = cached.value
        kept.snapshot.refreshDates[part] = cached.refreshDate
    }

    /// What the cache file `file` holds; nil when there's none, or it's held back or removed.
    private func cached<Value: Codable>(
        _ type: Value.Type,
        _ file: ListingFiles.CacheFile,
        heldBack: inout HeldBack
    ) throws -> ListingFiles.CachedPart<Value>? {
        switch try files.load(ListingFiles.CachedPart<Value>.self, from: .cache, named: file.rawValue) {
        case .value(let part)?:
            return part
        case .newer(let version)?:
            log.notice("The cached \(public: file.rawValue) is in version \(version), newer than the kit reads: kept")
            heldBack.cacheFiles.insert(file)
        case .malformed?, .retired?:
            log.warning("Couldn't read the cached \(public: file.rawValue): removed")
            try files.remove(from: .cache, named: file.rawValue)
        case nil:
            break
        }
        return nil
    }

    /// The records kept one to a file in `folder`.
    private func records<Record: Decodable>(
        _ type: Record.Type,
        in folder: ListingFiles.Folder,
        heldBack: inout HeldBack
    ) throws -> [Record] {
        var records: [Record] = []
        for name in try files.names(in: folder) {
            switch try files.load(type, from: folder, named: name) {
            case .value(let record)?:
                records.append(record)
            case .newer(let version)?:
                log.notice("A file of \(public: folder.rawValue) is in version \(version), newer than the kit reads")
                heldBack.keepsEveryPhoto = true
            case .malformed?:
                log.warning("Couldn't read a file of \(public: folder.rawValue): removed")
                try files.remove(from: folder, named: name)
            case .retired?:
                log.notice("Dropped a report version 1 queued: reports go to a report desk")
                try files.remove(from: folder, named: name)
            case nil:
                break
            }
        }
        return records
    }

    /// Notes that `part` of the snapshot changed, and keeps it for the next launch, unless its file is held back. Every
    /// change the centre keeps to a part comes through here, so a refresh in flight knows the part changed under it.
    func save(_ part: ListingsSnapshot.Part) {
        partChanges[part, default: 0] &+= 1
        let date = current.refreshDates[part]
        switch part {
        case .categories:
            if let categories = current.categories {
                saveCache(categories, to: .categories, refreshDate: date)
            }
        case .packages: saveCache(current.packages, to: .packages, refreshDate: date)
        case .ownListings: saveCache(current.ownListings, to: .ownListings, refreshDate: date)
        case .offers: saveCache(current.offers, to: .offers, refreshDate: date)
        case .savedSearches: saveCache(current.savedSearches, to: .savedSearches, refreshDate: date)
        case .allowances: saveCache(current.allowances, to: .allowances, refreshDate: date)
        case .savedListings:
            let missing = current.missingListings.sorted { $0.rawValue < $1.rawValue }
            let saved = ListingFiles.SavedSet(listings: confirmedSavedListings, missingIDs: missing)
            saveCache(saved, to: .savedListings, refreshDate: date)
        }
    }

    /// Keeps the listings viewed lately for the next launch.
    func saveViewedListings() {
        saveCache(current.viewedListings, to: .viewed, refreshDate: nil)
    }

    /// Keeps what each saved search alerted for the next launch.
    func saveAlertRecords() {
        saveCache(alertRecords, to: .savedSearchAlerts, refreshDate: nil)
    }

    /// Keeps `draft` for the next launch.
    func saveFile(of draft: ListingDraft) {
        saveRecord(draft, to: .drafts, named: ListingFiles.name(for: draft.id))
    }

    /// Keeps `write` for the next launch.
    func saveFile(of write: ListingWrite) {
        saveRecord(write, to: .writes, named: ListingFiles.name(for: write.id))
    }

    /// Removes the file of the record `id` in `folder`.
    func removeFile(of id: some RawRepresentable<String>, in folder: ListingFiles.Folder) {
        do {
            try files.remove(from: folder, named: ListingFiles.name(for: id))
        } catch {
            log.error("Couldn't remove a file of \(public: folder.rawValue): \(error)")
        }
    }

    /// Removes the files of photos that no draft and no change on its way shows, and no upload on its way reads.
    func removeUnusedPhotos() {
        guard !heldBack.keepsEveryPhoto else { return }
        var used: Set<String> = []
        for write in current.writes where write.isOnItsWay {
            if case .uploadPhoto(let id) = write.request {
                used.insert(ListingFiles.name(for: id))
            }
        }
        let contents = current.drafts.map(\.content) + current.writes.compactMap { write in
            write.isOnItsWay ? write.request.content : nil
        }
        for content in contents {
            for photo in content.photos {
                used.insert(ListingFiles.name(for: photo.id))
            }
        }
        do {
            let unused = try files.names(in: .photos).filter { !used.contains($0) }
            for name in unused {
                try files.remove(from: .photos, named: name)
            }
            if !unused.isEmpty {
                log.debug("Removed \(unused.count) photos no draft shows")
            }
        } catch {
            log.error("Couldn't remove the photos no draft shows: \(error)")
        }
    }

    // MARK: Helpers

    private func saveCache<Value: Codable>(_ value: Value, to file: ListingFiles.CacheFile, refreshDate: Date?) {
        guard !heldBack.cacheFiles.contains(file) else {
            log.debug("Left the cached \(public: file.rawValue) as it is: it's in a newer version")
            return
        }
        do {
            let part = ListingFiles.CachedPart(value: value, refreshDate: refreshDate)
            try files.save(part, to: .cache, named: file.rawValue)
        } catch {
            log.error("Couldn't keep the cached \(public: file.rawValue) for the next launch: \(error)")
        }
    }

    private func saveRecord(_ record: some Encodable, to folder: ListingFiles.Folder, named name: String) {
        do {
            try files.save(record, to: folder, named: name)
        } catch {
            log.error("Couldn't keep a file of \(public: folder.rawValue) for the next launch: \(error)")
        }
    }
}

extension ListingWrite {
    /// Whether the change is still on its way: waiting or being sent.
    var isOnItsWay: Bool {
        state == .waiting || state == .sending
    }
}

extension ListingWrite.Request {
    /// The content the request sends, for a new listing or an edit; nil for any other request.
    var content: ListingContent? {
        switch self {
        case .create(_, _, let content), .update(_, _, let content, _, _): content
        default: nil
        }
    }
}
