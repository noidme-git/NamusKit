import Foundation
import NamusKitPlaces

/// What a live location model keeps of a share on, to carry it on after the app relaunches: who it's for, until when,
/// how precise, and the sequence number its next update takes, as last noted.
struct SavedShare: Sendable, Hashable, Codable {
    var id: UUID
    var recipient: String
    var precision: LocationPrecision
    var startDate: Date
    var endDate: Date
    /// The sequence number of the next update as last noted: the share may have sent up to
    /// ``SavedShares/sequenceReserve`` updates since, so one carried on after a relaunch starts that many past it.
    var nextSequence: Int
}

/// The saved shares' stored form: a version, and the shares, so a later version can read or drop an older one.
enum SavedShares {
    /// The version written now.
    static let version = 1

    /// How many updates a share sends between notes of its next sequence number, and so how far past the number noted
    /// a share carried on after a relaunch starts: the numbers may skip ahead, never back, and the store isn't written
    /// at every update.
    static let sequenceReserve = 32

    private struct Stored: Codable {
        var version: Int
        var shares: [SavedShare]
    }

    static func encode(_ shares: [SavedShare]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(Stored(version: version, shares: shares.sorted { $0.startDate < $1.startDate }))
    }

    /// The shares in `data`.
    ///
    /// - Throws: `DecodingError` when the data is damaged, and ``UnsupportedVersion`` when a newer version wrote it.
    static func decode(_ data: Data) throws -> [SavedShare] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let stored = try decoder.decode(Stored.self, from: data)
        guard stored.version == version else { throw UnsupportedVersion() }
        return stored.shares
    }

    /// The saved shares were written by a version this one can't read.
    struct UnsupportedVersion: Error {}
}
