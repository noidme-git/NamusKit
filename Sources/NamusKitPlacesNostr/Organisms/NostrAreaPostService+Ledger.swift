import CryptoKit
import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitSync
import NamusKitWire

/// Where each of the person's posts went: the relays that may hold it, by its ID or its address, kept in a file store
/// so its withdrawal reaches each of them after a relaunch too, even a relay the app no longer names, while its relay
/// service holds it or makes one for the deletion that names it, as ``NostrAreaPostService/withdraw(_:key:)`` says;
/// with its kind, for the withdrawal's `k` tag, under signing for each cell, the cell its signer was chosen for, and
/// for each withdrawal of it not yet done, the deletion the configured relays took while other relays may take it only
/// later.
///
/// Each post has a file of its own, named by the SHA-256 of its name, in a NamusKitWire envelope whose form number
/// comes before the record as JSON. A file in a newer form than this version of the kit reads can't be read, so it's
/// left as it is and read as no record; one that's damaged reads as no record, and the next save replaces it.
///
/// It's on the device only, for the person's own posts, and holds no content: relays' URLs, a kind, a cell only where
/// one chose the signer, no finer than the signing length, and signed deletions by their withdrawals' write keys,
/// which name posts by ID and address.
struct RelayLedger: Sendable {
    /// What's kept about one post.
    struct Record: Codable, Hashable, Sendable {
        /// The relays that may hold the post and haven't yet taken its withdrawal.
        var relays: Set<URL> = []
        /// The post's kind, by number.
        var kind: Int?
        /// Under signing for each cell, the cell its signer was chosen for, at the signing length; nil under one
        /// signer, where the post's cells say nothing about who withdraws it.
        var cell: String?
        /// The post's deletions that the configured relays took while their withdrawals aren't done, as when other
        /// relays may take one only later, by the write key of the withdrawal that sent each, so a withdrawal sent
        /// again sends its own to them alone, whatever other withdrawals of the post sent; none when none waits.
        var deletions: [String: Deletion] = [:]

        /// Drops `relays` from those each deletion waits for.
        mutating func dropFromDeletions(_ relays: Set<URL>) {
            for key in deletions.keys {
                deletions[key]?.relays.subtract(relays)
            }
        }
    }

    /// A deletion the configured relays took, kept while its withdrawal isn't done.
    struct Deletion: Codable, Hashable, Sendable {
        /// The deletion, signed.
        var event: Event
        /// The relays still to take it: those that may take it when it's sent again, less those that took a newer
        /// version of the post at its address since, which replaced the version it deletes there. None once they
        /// all have it, while the withdrawal waits for relays to take another of its deletions.
        var relays: Set<URL>
    }

    let store: any FileStore
    /// The directory of the store the records are in.
    let directory: String

    /// The record kept under `name`; nil when there's none, or it can't be read.
    ///
    /// - Throws: What the store throws when it can't read the file now.
    func load(_ name: String) throws -> Record? {
        guard let data = try store.load(path(of: name)) else { return nil }
        do {
            switch try Self.format.decode(data) {
            case .known(.first, let payload):
                return try JSONDecoder().decode(Record.self, from: payload)
            case .unknown:
                return nil
            }
        } catch {
            return nil
        }
    }

    /// Keeps `record` under `name`, or removes the file once no relay is left to reach and no deletion waits.
    ///
    /// - Throws: What the store throws when it can't write or remove the file.
    func save(_ record: Record, as name: String) throws {
        guard !record.relays.isEmpty || !record.deletions.isEmpty else {
            try store.remove(path(of: name))
            return
        }
        try store.save(Self.format.encode(JSONEncoder().encode(record), version: .first), to: path(of: name))
    }

    /// Removes every record.
    ///
    /// - Throws: What the store throws when it can't remove them.
    func removeAll() throws {
        try store.remove(directory)
    }

    /// The file of the record under `name`.
    private func path(of name: String) -> String {
        "\(directory)/\(Hex.encode(SHA256.hash(data: Data(name.utf8)))).json"
    }

    private static var format: EnvelopeFormat<Version> {
        EnvelopeFormat()
    }

    /// The forms a record's file is written in.
    private enum Version: UInt8 {
        /// The record as JSON.
        case first = 1
    }
}

extension RelayLedger.Record {
    /// Reads a record from its JSON: one written before records kept a deletion for each withdrawal, or without any,
    /// keeps none.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        relays = try container.decode(Set<URL>.self, forKey: .relays)
        kind = try container.decodeIfPresent(Int.self, forKey: .kind)
        cell = try container.decodeIfPresent(String.self, forKey: .cell)
        deletions = try container.decodeIfPresent([String: RelayLedger.Deletion].self, forKey: .deletions) ?? [:]
    }
}

extension NostrAreaPostService {
    // MARK: Data wipe

    /// Adds the service's steps to a data wipe: in its erase phase, the events being sent are erased, as the
    /// transport's own step does, and the record of where each post went, and the answers kept for write keys are
    /// forgotten.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        transport.register(into: &registry)
        registry.add(DataWipe.Step("area-post-service:\(ledger.directory)") { try await self.eraseRecords() })
    }

    /// Erases the record of where each post went, and forgets the answers kept for write keys.
    func eraseRecords() throws {
        do {
            try ledger.removeAll()
        } catch {
            log.error("Couldn't erase where each post went: \(error)")
            throw error
        }
        writes.forgetAnswers()
        ephemeralIDs = []
        log.notice("Erased where each post went")
    }

    // MARK: Ledger

    /// The record kept under `name`; nil when there's none.
    ///
    /// - Throws: ``AreaPostError/unavailable`` when the store can't read it now, such as while the device is locked.
    func loadRecord(_ name: String) throws(AreaPostError) -> RelayLedger.Record? {
        do {
            return try ledger.load(name)
        } catch {
            log.warning("Couldn't read where a post went: \(error)")
            throw .unavailable
        }
    }

    /// Adds `relays` to the record of `post`, with its kind and the cell it was signed for, if any. Those of `took`,
    /// the relays that took this version, no longer wait for any deletion of an older version at its address: this one
    /// replaced it there.
    func record(_ relays: Set<URL>, took: Set<URL>, of post: AreaPost<Body>, kind: Event.Kind, cell: Geohash?) {
        let name = Self.name(of: post)
        var record = (try? loadRecord(name)) ?? RelayLedger.Record()
        record.relays.formUnion(relays)
        record.kind = kind.rawValue
        record.cell = cell?.rawValue
        if post.address != nil {
            record.dropFromDeletions(took)
        }
        save(record, as: name)
    }

    /// Drops `done`, the relays done with a deletion of the post under `name`, from its record and from those each
    /// deletion its record keeps waits for, and keeps `kept` as the withdrawal `key`'s, in place of the one it kept
    /// before; or, given none, forgets the withdrawal's, and only its. A post with no record gets one to keep a
    /// deletion.
    func record(
        _ done: Set<URL>,
        keeping kept: RelayLedger.Deletion?,
        of key: AreaPost<Body>.WriteKey,
        for name: String
    ) {
        let loaded: RelayLedger.Record?
        do {
            loaded = try loadRecord(name)
        } catch {
            return
        }
        guard var record = loaded ?? kept.map({ _ in RelayLedger.Record() }) else { return }
        record.relays.subtract(done)
        record.dropFromDeletions(done)
        if let kept {
            record.relays.formUnion(kept.relays)
        }
        record.deletions[key.rawValue] = kept
        save(record, as: name)
    }

    func save(_ record: RelayLedger.Record, as name: String) {
        do {
            try ledger.save(record, as: name)
        } catch {
            log.warning("Couldn't keep where a post went: \(error)")
        }
    }

    /// The name of the record of the post `target` names.
    static func name(of target: AreaPost<Body>.Target) -> String {
        switch target {
        case .post(let id): "e:\(id.rawValue)"
        case .address(let address): "a:\(address.rawValue)"
        }
    }

    /// The name of the record of `post`: its address, when it's replaceable, or its ID.
    static func name(of post: AreaPost<Body>) -> String {
        name(of: post.address.map { .address($0) } ?? .post(post.id))
    }
}
