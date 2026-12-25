import CryptoKit
import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitSync
import NamusKitWire

/// Where each of the person's posts went: the relays that may hold it, by its ID or its address, kept in a file store
/// so its withdrawal reaches each of them after a relaunch too, even a relay the app no longer names, while its relay
/// service holds it or, when the configuration names its relays, makes one for it, as
/// ``NostrAreaPostService/withdraw(_:key:)`` says; with its kind, for the withdrawal's `k` tag, and under signing for
/// each cell, the cell its signer was chosen for.
///
/// Each post has a file of its own, named by the SHA-256 of its name, in a NamusKitWire envelope whose form number
/// comes before the record as JSON. A file in a newer form than this version of the kit reads can't be read, so it's
/// left as it is and read as no record; one that's damaged reads as no record, and the next save replaces it.
///
/// It's on the device only, for the person's own posts, and holds no content: relays' URLs, a kind, and a cell only
/// where one chose the signer, no finer than the signing length.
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

    /// Keeps `record` under `name`, or removes the file once no relay is left to reach.
    ///
    /// - Throws: What the store throws when it can't write or remove the file.
    func save(_ record: Record, as name: String) throws {
        guard !record.relays.isEmpty else {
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

    // MARK: Withdrawing

    /// Withdraws `targets`, once for `key`: a deletion (NIP-09) of each, by the key that signed it, to every configured
    /// relay and every relay it was recorded on, or every mirror when no record of it was kept, as it may be on any of
    /// them. A relay that answers the deletion for good is done with it, and no longer recorded: it took it or had it,
    /// or refused it in a way sending it again won't change. The withdrawal is done once each configured relay has the
    /// deletion and no other relay it went to may take it when it's sent again. While one may, as when the relay
    /// service deferred the deletion there for the relay's health, or the relay failed, didn't answer in time, was
    /// rate-limited, erred or wants credentials, the withdrawal fails in a way that's sent again, its other deletions
    /// sent first, and the same withdrawal sent again with `key` reaches the relays still recorded, after a relaunch
    /// too. A recorded relay the relay service no longer holds is sent it only when the configuration names its
    /// ``Configuration/relays``, through a relay the service makes for it, as a `RelayPool` given a `makeRelay` does;
    /// else it isn't, and stays recorded until a withdrawal reaches it. Someone else's posts are left out. Sent again
    /// with `key` while the first is being sent, it waits for that one's answer; a withdrawal runs to its answer even
    /// when the task that asked for it is cancelled.
    ///
    /// - Throws: ``AreaPostError/unsupported`` when a target is an ephemeral post, ``AreaPostError/unavailable`` when
    ///   where a post went can't be read now, before anything is sent, and what the configured relays' answers mean.
    ///   While another relay may take a deletion later, ``AreaPostError/rateLimited(retryAfter:)``, for the longest
    ///   wait given, when one was deferred or rate-limited, and ``AreaPostError/unavailable`` otherwise.
    public func withdraw(
        _ targets: Set<AreaPost<Body>.Target>,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) {
        try await once(key, in: \.withdrawals) { try await self.sendDeletions(of: targets, key: key) }
    }

    /// Withdraws `targets` as ``withdraw(_:key:)`` says, for its first call with `key`.
    func sendDeletions(
        of targets: Set<AreaPost<Body>.Target>,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) {
        for case .post(let id) in targets where ephemeralIDs.contains(id) {
            log.warning("Write \(redacted: key.rawValue) names an ephemeral post, which can't be withdrawn")
            throw .unsupported
        }
        let requests = try await withdrawals(of: targets)
        var pending = PendingRelays()
        for withdrawal in requests {
            pending.formUnion(try await send(withdrawal, key: key))
        }
        if let failure = pending.error {
            log.warning("""
                \(pending.relays.count) relay(s) may take write \(redacted: key.rawValue)'s deletion when it's sent \
                again: \(failure)
                """)
            throw failure
        }
        let named = requests.reduce(0) { $0 + $1.ids.count + $1.addresses.count }
        log.info("Withdrew \(named) of \(targets.count) post(s) in \(requests.count) deletion(s)")
    }

    /// Sends `withdrawal`'s deletion to the configured relays and its own, or to every relay the relay service holds
    /// when the configuration names none, records which have it, and gives those of its relays that may take it when
    /// it's sent again. It goes through the transport, as posts do: signed as it's sent, mined when a relay asks for
    /// proof of work, and the same deletion sent again when the write is tried again after a lost answer.
    ///
    /// - Throws: What the configured relays' answers mean, as for a post.
    func send(_ withdrawal: Withdrawal, key: AreaPost<Body>.WriteKey) async throws(AreaPostError) -> PendingRelays {
        let unsigned: UnsignedEvent
        do throws(NostrError) {
            unsigned = try UnsignedEvent.deletion(
                of: withdrawal.ids, kinds: withdrawal.kinds, addresses: withdrawal.addresses,
                by: withdrawal.signer.publicKey, createdAt: now()
            )
        } catch {
            log.error("Write \(redacted: key.rawValue)'s deletion can't be made: \(error)")
            throw .unsupported
        }
        let item = Outbox.Item(
            id: "\(key.rawValue)/\(withdrawal.signer.publicKey.hexEncodedString())",
            destination: deletions.destination,
            event: unsigned,
            priority: .high
        )
        let plan = PublishPlan(
            relays: configuration.relays.map { $0.union(withdrawal.relays) },
            acceptance: configuration.relays.map { .these($0) } ?? .anyOne,
            proofOfWork: configuration.proofOfWork,
            heldAnswer: configuration.heldAnswer
        )
        deletions.begin(SendingDeletions.Deletion(signer: withdrawal.signer, plan: plan), for: item.id)
        defer { deletions.end(item.id) }
        let result: PublishResult
        do {
            result = try await transport.publish(item)
        } catch {
            let failure = AreaPostError(failure: error)
            log.warning("Write \(redacted: key.rawValue)'s deletion wasn't sent: \(failure)")
            throw failure
        }
        let answered = Self.answered(result.outcomes, held: configuration.heldAnswer)
        for name in withdrawal.names {
            unrecord(answered, for: name)
        }
        if let failure = Self.error(of: result, held: configuration.heldAnswer) {
            log.warning("The relays didn't take write \(redacted: key.rawValue): \(public: result.verdict), \(failure)")
            throw failure
        }
        return Self.pending(of: withdrawal.relays, in: result, held: configuration.heldAnswer)
    }

    /// A deletion to send, of posts one key signed: the signer, the posts by ID and by address with their kinds, the
    /// relays they may be on, and the names of their records.
    struct Withdrawal {
        let signer: any NostrSigner
        var ids: [Event.ID] = []
        var addresses: [Event.Address] = []
        var kinds: Set<Event.Kind> = []
        var relays: Set<URL> = []
        var names: [String] = []
    }

    /// The withdrawals of `targets`, one for each key that signed them: each post's kind, signer and relays from its
    /// record, or for a post with none, as the service signs and the feed keeps posts, and every mirror, as a post
    /// whose record couldn't be kept, or that was published elsewhere, may be on any of them. Someone else's posts are
    /// left out.
    ///
    /// - Throws: ``AreaPostError/unavailable`` when a post's record can't be read now, as the relays it names would be
    ///   missed, and what finding a post's signer throws.
    func withdrawals(of targets: Set<AreaPost<Body>.Target>) async throws(AreaPostError) -> [Withdrawal] {
        var byAuthor: [PublicKey: Withdrawal] = [:]
        for target in targets.sorted(by: { Self.name(of: $0) < Self.name(of: $1) }) {
            let name = Self.name(of: target)
            let record = try loadRecord(name)
            guard let signer = try await signer(for: target, record: record) else { continue }
            var withdrawal = byAuthor[signer.publicKey] ?? Withdrawal(signer: signer)
            switch target {
            case .post(let id):
                guard let eventID = try? Event.ID(hexEncoded: id.rawValue) else { continue }
                withdrawal.ids.append(eventID)
                withdrawal.kinds.formUnion(record?.kind.map { [Event.Kind(rawValue: $0)] } ?? storedKinds)
            case .address(let address):
                guard let address = Event.Address(tagValue: address.rawValue),
                      address.author == signer.publicKey else { continue }
                withdrawal.addresses.append(address)
            }
            withdrawal.relays.formUnion(record?.relays ?? configuration.mirrors)
            withdrawal.names.append(name)
            byAuthor[signer.publicKey] = withdrawal
        }
        return byAuthor.sorted { $0.key.hexEncodedString() < $1.key.hexEncodedString() }.map(\.value)
    }

    /// The signer of the post `target` names: the one signer, or under signing for each cell, the signer of the cell
    /// its record keeps, or of the post as the relays serve it; nil when it can't be told.
    func signer(
        for target: AreaPost<Body>.Target,
        record: RelayLedger.Record?
    ) async throws(AreaPostError) -> (any NostrSigner)? {
        if case .single(let signer) = signing {
            return signer
        }
        var scope = record?.cell.flatMap(Geohash.init(rawValue:)).map { AreaScope($0, lengths: $0.length...$0.length) }
        if scope == nil {
            scope = try await posts([target]).first?.scope
        }
        guard let scope else { return nil }
        return try await signer(for: scope)
    }

    /// The kinds the feed keeps posts in, for a withdrawal by ID of a post with no record: never an ephemeral kind or
    /// a deletion's.
    var storedKinds: Set<Event.Kind> {
        mapping.codec.kinds.filter { !$0.isEphemeral && $0 != .deletion }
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

    /// Adds `relays` to the record under `name`, with the post's kind and the cell it was signed for, if any.
    func record(_ relays: Set<URL>, kind: Event.Kind, cell: Geohash?, for name: String) {
        var record = (try? loadRecord(name)) ?? RelayLedger.Record()
        record.relays.formUnion(relays)
        record.kind = kind.rawValue
        record.cell = cell?.rawValue
        save(record, as: name)
    }

    /// Drops `relays` from the record under `name`: they've answered its withdrawal.
    func unrecord(_ relays: Set<URL>, for name: String) {
        guard var record = try? loadRecord(name) else { return }
        record.relays.subtract(relays)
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
