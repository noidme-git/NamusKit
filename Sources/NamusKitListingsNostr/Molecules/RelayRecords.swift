import CryptoKit
import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitWire

/// Where each of the person's listings went, by its address, kept in a file store so it outlasts a relaunch: the relays
/// that may hold a version of it, so its deletion reaches each of them, even one the app has since dropped; once it's
/// deleted or sold, its deletion and the version that deletion ends, until every relay has taken the deletion; and once
/// it's deleted, its photos, until the photo host has deleted them.
///
/// Each listing has a file of its own, named by the SHA-256 of its address, in a NamusKitWire envelope whose form
/// number comes before the record as JSON. A file in a newer form than this version of the kit reads can't be read, so
/// it's left as it is; one that's damaged reads as no record, and the next save replaces it.
struct RelayRecords {
    /// What's kept about one listing.
    struct Record: Codable, Hashable {
        /// The relays that may have the listing: those that may hold a version of it and aren't done with its
        /// deletion.
        var relays: Set<URL> = []
        /// The listing's deletion, once its owner deleted it or sold it: the one event every relay is sent.
        var deletion: Event?
        /// The version the deletion ends, as its owner last published it.
        var endedVersion: Event?
        /// The addresses of the deleted listing's photos still to delete from the photo host; none for a sold
        /// listing, whose sold copy still shows them.
        var photos: Set<URL> = []
    }

    /// The form a record's file is in from a newer version of the kit, which this version doesn't read.
    struct NewerForm: Error {}

    let store: any FileStore
    /// The directory of the store the records are in.
    let directory: String

    /// The record of the listing at `address`; an empty one when there's none.
    ///
    /// - Throws: What the store throws when it can't read the file now, and ``NewerForm``.
    func load(_ address: Event.Address) throws -> Record {
        guard let data = try store.load(path(of: address)) else { return Record() }
        do {
            switch try Self.format.decode(data) {
            case .known(.first, let payload):
                return try JSONDecoder().decode(Record.self, from: payload)
            case .unknown(let version, _) where version > UInt64(Version.newest.rawValue):
                throw NewerForm()
            case .unknown:
                return Record()
            }
        } catch is DecodingError {
            return Record()
        } catch is WireError {
            return Record()
        }
    }

    /// Keeps `record` as the listing's at `address`, or removes the listing's file once no relay may have it and no
    /// photo of it is left to delete.
    ///
    /// - Throws: What the store throws when it can't write or remove the file.
    func save(_ record: Record, for address: Event.Address) throws {
        guard !record.relays.isEmpty || !record.photos.isEmpty else {
            try store.remove(path(of: address))
            return
        }
        try store.save(Self.format.encode(JSONEncoder().encode(record), version: .first), to: path(of: address))
    }

    /// The file of the listing at `address`.
    private func path(of address: Event.Address) -> String {
        "\(directory)/\(Hex.encode(SHA256.hash(data: Data(address.tagValue.utf8)))).json"
    }

    private static var format: EnvelopeFormat<Version> {
        EnvelopeFormat()
    }

    /// The forms a record's file is written in.
    private enum Version: UInt8 {
        /// The record as JSON.
        case first = 1

        /// The newest form this version of the kit reads and writes.
        static let newest = Self.first
    }
}
