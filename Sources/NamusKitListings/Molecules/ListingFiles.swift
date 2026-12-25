import Foundation
import NamusKitCore
import NamusKitWire

/// The files a ``ListingCenter`` keeps under its directory of a store, and the one format they're written in: a Wire
/// envelope of ``ListingsFileVersion``, around JSON, or around TLV records for a photo's bytes.
///
/// A file in a newer version than this kit reads comes back as ``Loaded/newer(version:)``, for the caller to leave as
/// it is; one that can't be read comes back as ``Loaded/malformed``, for the caller to remove; and a change version 1
/// queued that this version no longer makes, a report of a listing, comes back as ``Loaded/retired``, for the caller
/// to remove without sending it. A store's own failure, such as `CoreError.deviceLocked` before the first unlock, is
/// thrown. It doesn't log: the centre that calls it logs what each result means.
struct ListingFiles: Sendable {
    /// A folder of the directory, each holding one kind of file.
    enum Folder: String {
        /// One file a snapshot part, named by ``ListingFiles/CacheFile``.
        case cache
        /// One file a draft.
        case drafts
        /// One file a change on its way.
        case writes
        /// One file a photo's bytes, for a photo not uploaded yet.
        case photos
    }

    /// The files of the cache folder: one for each snapshot part, the listings viewed lately, and what each saved
    /// search alerted.
    enum CacheFile: String, CaseIterable {
        case categories
        case packages
        case ownListings = "own-listings"
        case offers
        case savedSearches = "saved-searches"
        case allowances
        case savedListings = "saved-listings"
        case viewed
        case savedSearchAlerts = "saved-search-alerts"

        /// The file a snapshot part is kept in.
        init(_ part: ListingsSnapshot.Part) {
            switch part {
            case .categories: self = .categories
            case .packages: self = .packages
            case .ownListings: self = .ownListings
            case .offers: self = .offers
            case .savedSearches: self = .savedSearches
            case .allowances: self = .allowances
            case .savedListings: self = .savedListings
            }
        }
    }

    /// What a file held.
    enum Loaded<Value> {
        /// The value, read.
        case value(Value)
        /// What an older version kept that this one doesn't: a report of a listing version 1 queued as a change, in a
        /// change's file or the outbox's item, since a listing is reported through a report desk now.
        case retired
        /// A version newer than this kit reads, kept as it is for a version that reads it.
        case newer(version: UInt64)
        /// Bytes this kit can't read, nor will a later version.
        case malformed
    }

    /// A snapshot part as a cache file keeps it: its value and when it was refreshed.
    struct CachedPart<Value: Codable>: Codable {
        /// The part's value.
        var value: Value
        /// When the backend last gave it; nil for a part changed only by answers and time.
        var refreshDate: Date?
    }

    /// The saved listings as their cache file keeps them.
    struct SavedSet: Codable, Hashable {
        /// The listings saved as the backend confirmed them, or as the device keeps them when the backend keeps none,
        /// the latest saved first; not the saves and unsaves on their way, which the changes' own files keep.
        var listings: [SavedListing]
        /// The saved listings the backend said it no longer has.
        var missingIDs: [Listing.ID]
    }

    /// A photo's bytes as its file keeps them.
    struct StoredPhoto: Sendable, Hashable {
        /// The image's media type, such as "image/jpeg".
        var contentType: String
        /// The encoded image.
        var data: Data
    }

    let store: any FileStore
    let directory: String

    /// The name of the file a record with the identifier `id` is kept in: the identifier's bytes in hex, so any
    /// identifier makes a name a store accepts.
    static func name(for id: some RawRepresentable<String>) -> String {
        Hex.encode(Data(id.rawValue.utf8))
    }

    /// The names of the files in `folder`, sorted.
    func names(in folder: Folder) throws -> [String] {
        try store.contentsOfDirectory(at: path(of: folder))
    }

    /// What the file `name` in `folder` holds, or nil when there's no such file.
    func load<Value: Decodable>(_ type: Value.Type, from folder: Folder, named name: String) throws -> Loaded<Value>? {
        try load(from: folder, named: name) { payload in try JSONDecoder().decode(type, from: payload) }
    }

    /// Saves `value` to the file `name` in `folder`, replacing what it held.
    func save(_ value: some Encodable, to folder: Folder, named name: String) throws {
        try store.save(Self.encode(value), to: path(of: folder, name))
    }

    /// What the photo file `name` holds, or nil when there's no such file.
    func loadPhoto(named name: String) throws -> Loaded<StoredPhoto>? {
        try load(from: .photos, named: name) { payload in
            let fields = try TLVFields(decoding: payload, repeats: .never, malformed: ListingsError.malformed)
            guard let contentType = try fields.string(1), let data = try fields.data(2) else {
                throw ListingsError.malformed
            }
            return StoredPhoto(contentType: contentType, data: data)
        }
    }

    /// Saves `photo` to the photo file `name`, replacing what it held.
    func savePhoto(_ photo: StoredPhoto, named name: String) throws {
        var writer = TLVFieldWriter()
        writer.append(1, photo.contentType)
        writer.append(2, photo.data)
        try store.save(Self.format.encode(writer.encoded(), version: .newest), to: path(of: .photos, name))
    }

    /// Removes the file `name` in `folder`; nothing happens when there's none.
    func remove(from folder: Folder, named name: String) throws {
        try store.remove(path(of: folder, name))
    }

    /// Removes the directory, with every file in it, those of other versions and the outbox's among them.
    func removeAll() throws {
        try store.remove(directory)
    }

    /// `value` as a file or an outbox payload holds it: the envelope's current version, then the value as JSON.
    static func encode(_ value: some Encodable) throws -> Data {
        try format.encode(JSONEncoder().encode(value), version: .newest)
    }

    /// The value `bytes` hold, written by ``encode(_:)``.
    static func decode<Value: Decodable>(_ type: Value.Type, from bytes: Data) -> Loaded<Value> {
        decoded(bytes) { payload in try JSONDecoder().decode(type, from: payload) }
    }

    // MARK: Helpers

    /// The envelope every file is written in.
    private static let format = EnvelopeFormat<ListingsFileVersion>()

    /// The path of `folder`, or of the file `name` in it.
    private func path(of folder: Folder, _ name: String? = nil) -> String {
        [directory, folder.rawValue, name].compactMap { $0 }.joined(separator: "/")
    }

    /// What the file `name` in `folder` holds, its payload read by `read`; nil when there's no such file.
    private func load<Value>(
        from folder: Folder,
        named name: String,
        _ read: (Data) throws -> Value
    ) throws -> Loaded<Value>? {
        try store.load(path(of: folder, name)).map { Self.decoded($0, read) }
    }

    /// What `bytes` hold, its payload read by `read`: a version 1 payload as this version reads it, a listing's
    /// moderation in its earlier form among it (``ListingModeration``), but for a report version 1 queued, which is
    /// retired before it's read, however the kit's types read it.
    private static func decoded<Value>(_ bytes: Data, _ read: (Data) throws -> Value) -> Loaded<Value> {
        switch try? format.decode(bytes) {
        case .known(let version, let payload)?:
            if version == .first, FirstVersionReport.isReport(payload) {
                return .retired
            }
            guard let value = try? read(payload) else { return .malformed }
            return .value(value)
        case .unknown(let version, _)? where version > UInt64(ListingsFileVersion.newest.rawValue):
            return .newer(version: version)
        case .unknown?, nil:
            return .malformed
        }
    }
}

/// The versions of the files a ``ListingCenter`` keeps. A new one comes only when the newest can't hold what's kept,
/// and the centre leaves a file in a version newer than it knows as it is.
enum ListingsFileVersion: UInt8 {
    /// JSON, or for a photo TLV records: 1 the media type, 2 the bytes.
    case first = 1
    /// As the first, but a listing's moderation is a ``ListingModeration``, NamusKitModeration's decision beside the
    /// listing's own fields, a listing may keep the warning shown before it, and no change reports a listing.
    case second = 2

    /// The newest version this kit reads and writes.
    static let newest = Self.second
}

/// A change version 1 queued to report a listing: in a change's file, `{"request":{"report":…},…}`, or in the outbox's
/// item, `{"report":…}`. The second version makes no such change, since a listing is reported through a report desk,
/// and reads none as a change, though the deprecated `ListingWrite.Request.report` would decode it.
private struct FirstVersionReport: Decodable {
    private enum Key: String, CodingKey {
        case report
        case request
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        guard !container.contains(.report) else { return }
        let request = try container.nestedContainer(keyedBy: Key.self, forKey: .request)
        guard request.contains(.report) else {
            throw DecodingError.dataCorruptedError(forKey: .request, in: container, debugDescription: "Not a report")
        }
    }

    /// Whether `payload`, a file's JSON, holds such a change.
    static func isReport(_ payload: Data) -> Bool {
        (try? JSONDecoder().decode(Self.self, from: payload)) != nil
    }
}
