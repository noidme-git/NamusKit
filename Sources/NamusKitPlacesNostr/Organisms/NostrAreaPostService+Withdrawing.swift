import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitSync

extension NostrAreaPostService {
    // MARK: Withdrawing

    /// Withdraws `targets`, once for `key`: a deletion (NIP-09) of each, by the key that signed it, to every configured
    /// relay and every relay it was recorded on, or every mirror when no record of it was kept, as it may be on any of
    /// them. A relay that answers the deletion for good is done with it, and no longer recorded: it took it or had it,
    /// or refused it in a way sending it again won't change. The withdrawal is done once each configured relay has the
    /// deletion and no other relay it went to may take it when it's sent again. While one may, as when the relay
    /// service deferred the deletion there for the relay's health, pausing its writes or resting it, or the relay
    /// failed, didn't answer in time, was rate-limited, erred or wants credentials, the withdrawal throws
    /// ``AreaPostError/copiesPending`` once its other deletions have gone, whatever wait that relay or the relay
    /// service keeps to. The deletion the configured relays took is kept in the record under `key`, beside those of
    /// other withdrawals of the post, so the same withdrawal sent again with `key`, after a relaunch too, sends that
    /// same deletion to the relays still to take it, and to no other: a version published at an address since stays
    /// where it went. A recorded relay the relay service no longer holds is sent a deletion only when the deletion
    /// names it, through a relay the relay service makes for it, as a `RelayPool` given a `makeRelay` does: a new
    /// deletion names the relays recorded when the configuration names its ``Configuration/relays``, and a kept one
    /// those still to take it. Else it isn't, and stays recorded until a withdrawal reaches it. Someone else's posts
    /// are left out. Sent again with `key` while the first is being sent, it waits for that one's answer; a withdrawal
    /// runs to its answer even when the task that asked for it is cancelled.
    ///
    /// - Throws: ``AreaPostError/unsupported`` when a target is an ephemeral post, ``AreaPostError/unavailable`` when
    ///   where a post went can't be read now, before anything is sent, what the configured relays' answers mean, and
    ///   ``AreaPostError/copiesPending`` while another relay may take a deletion the configured relays have.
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
        let (kept, requests) = try await withdrawals(of: targets, key: key)
        var sent = Sent()
        for deletion in kept {
            sent.formUnion(await resend(deletion, key: key))
        }
        do {
            for withdrawal in requests {
                sent.formUnion(try await send(withdrawal, key: key))
            }
        } catch {
            record(sent, of: key, isDone: false)
            throw error
        }
        record(sent, of: key, isDone: sent.pending.isEmpty)
        guard sent.pending.isEmpty else {
            let failure = AreaPostError.copiesPending
            log.warning("""
                \(sent.pending.count) relay(s) may take write \(redacted: key.rawValue)'s deletion when it's sent \
                again: \(failure)
                """)
            throw failure
        }
        let named = requests.reduce(0) { $0 + $1.ids.count + $1.addresses.count }
        log.info("""
            Withdrew \(named + kept.reduce(0) { $0 + $1.relays.count }) of \(targets.count) post(s) in \
            \(requests.count + kept.count) deletion(s)
            """)
    }

    /// Sends `withdrawal`'s deletion to the configured relays and its own, or to every relay the relay service holds
    /// when the configuration names none, and gives what that leaves of each post it names. It goes through the
    /// transport, as posts do: signed as it's sent, mined when a relay asks for proof of work, and the same deletion
    /// sent again when the write is tried again before the configured relays have it.
    ///
    /// - Throws: What the configured relays' answers mean, as for a post, once the relays that answered for good are no
    ///   longer recorded.
    func send(_ withdrawal: Withdrawal, key: AreaPost<Body>.WriteKey) async throws(AreaPostError) -> Sent {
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
        let relays = withdrawal.allRelays
        let plan = PublishPlan(
            relays: configuration.relays.map { $0.union(relays) },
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
        if let failure = Self.error(of: result, held: configuration.heldAnswer) {
            for name in withdrawal.relays.keys {
                record(answered, keeping: nil, of: key, for: name)
            }
            log.warning("The relays didn't take write \(redacted: key.rawValue): \(public: result.verdict), \(failure)")
            throw failure
        }
        let pending = Self.pending(of: relays, in: result, held: configuration.heldAnswer)
        let event = await signedDeletion(of: item.id, id: result.eventID, by: withdrawal.signer.publicKey)
        var sent = Sent(pending: pending)
        for (name, recorded) in withdrawal.relays {
            let waiting = recorded.intersection(pending)
            let kept = event.map { RelayLedger.Deletion(event: $0, relays: waiting) }
            sent.posts[name] = SentPost(done: answered, kept: kept)
        }
        return sent
    }

    /// Sends `kept`, a deletion the configured relays took for the withdrawal `key`, again to the relays still to take
    /// it, and to no other, and gives what that leaves of each post it names. Their answers never fail the withdrawal.
    func resend(_ kept: KeptDeletion, key: AreaPost<Body>.WriteKey) async -> Sent {
        let relays = kept.relays.values.reduce(into: Set<URL>()) { $0.formUnion($1) }
        var answered: Set<URL> = []
        var sent = Sent()
        if !relays.isEmpty {
            let plan = PublishPlan(
                relays: relays, priority: .low, proofOfWork: configuration.proofOfWork,
                heldAnswer: configuration.heldAnswer
            )
            let result = await self.relays.publish(kept.event, plan: plan)
            answered = Self.answered(result.outcomes, held: configuration.heldAnswer)
            sent.pending = Self.pending(of: relays, in: result, held: configuration.heldAnswer)
            log.info("""
                \(answered.count) of \(relays.count) relay(s) answered write \(redacted: key.rawValue)'s deletion \
                sent again
                """)
        }
        for (name, waiting) in kept.relays {
            let done = answered.intersection(waiting)
            let deletion = RelayLedger.Deletion(event: kept.event, relays: waiting.subtracting(done))
            sent.posts[name] = SentPost(done: done, kept: deletion)
        }
        return sent
    }

    /// The deletion with the ID `id` the transport's item `itemID` sent: the one the transport made in this send, or,
    /// when it sent one it kept from an earlier run, as the configured relays serve it; nil when they serve none.
    func signedDeletion(of itemID: String, id: Event.ID, by author: PublicKey) async -> Event? {
        if let made = deletions.made.take(itemID, matching: id) {
            return made
        }
        let served = try? await storedEvents([Filter(ids: [id])])
        return served?.first { $0.id == id && $0.kind == .deletion && $0.author == author }
    }

    /// Records what `sent` left of each post: the relays done with its deletion are no longer recorded, and while the
    /// withdrawal `key` isn't done, the deletion the configured relays took is kept as its own with the relays still to
    /// take it, none when they all have, so the withdrawal sent again sends it to those alone, and nothing new for the
    /// post. Once it's done (`isDone`), its deletion is forgotten, and other withdrawals' are kept.
    func record(_ sent: Sent, of key: AreaPost<Body>.WriteKey, isDone: Bool) {
        for (name, post) in sent.posts {
            record(post.done, keeping: isDone ? nil : post.kept, of: key, for: name)
        }
    }

    /// What one deletion left of a post.
    struct SentPost {
        /// The relays done with the deletion: they took it or had it, or refused it for good.
        var done: Set<URL>
        /// The deletion the configured relays took, with the relays still to take it; nil when it can't be kept.
        var kept: RelayLedger.Deletion?
    }

    /// What a withdrawal's deletions left of each post they name.
    struct Sent {
        /// The relays that may take one of the deletions when it's sent again.
        var pending: Set<URL> = []
        /// What each deletion left of each post, by the name of its record.
        var posts: [String: SentPost] = [:]

        /// Adds what another of the withdrawal's deletions left.
        mutating func formUnion(_ other: Self) {
            pending.formUnion(other.pending)
            posts.merge(other.posts) { $1 }
        }
    }

    /// A deletion to send, of posts one key signed: the signer, the posts by ID and by address with their kinds, and
    /// the relays each may be on, by the name of its record.
    struct Withdrawal {
        let signer: any NostrSigner
        var ids: [Event.ID] = []
        var addresses: [Event.Address] = []
        var kinds: Set<Event.Kind> = []
        var relays: [String: Set<URL>] = [:]

        /// The relays any of the posts may be on.
        var allRelays: Set<URL> {
            relays.values.reduce(into: []) { $0.formUnion($1) }
        }
    }

    /// A deletion the configured relays took for a withdrawal, kept while relays may take it later: the event, and the
    /// relays still to take it, by the name of the record of each post it names.
    struct KeptDeletion {
        let event: Event
        var relays: [String: Set<URL>] = [:]
    }

    /// The deletions the configured relays took for the withdrawal `key` that its posts' records keep, and the
    /// withdrawals of the rest of `targets`, one for each key that signed them: each post's kind, signer and relays
    /// from its record, or for a post with none, as the service signs and the feed keeps posts, and every mirror, as a
    /// post whose record couldn't be kept, or that was published elsewhere, may be on any of them. Someone else's posts
    /// are left out.
    ///
    /// - Throws: ``AreaPostError/unavailable`` when a post's record can't be read now, as the relays it names would be
    ///   missed, and what finding a post's signer throws.
    func withdrawals(
        of targets: Set<AreaPost<Body>.Target>,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) -> (kept: [KeptDeletion], withdrawals: [Withdrawal]) {
        var kept: [Event.ID: KeptDeletion] = [:]
        var byAuthor: [PublicKey: Withdrawal] = [:]
        for target in targets.sorted(by: { Self.name(of: $0) < Self.name(of: $1) }) {
            let name = Self.name(of: target)
            let record = try loadRecord(name)
            if let deletion = record?.deletions[key.rawValue] {
                kept[deletion.event.id, default: KeptDeletion(event: deletion.event)].relays[name] = deletion.relays
                continue
            }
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
            withdrawal.relays[name] = record?.relays ?? configuration.mirrors
            byAuthor[signer.publicKey] = withdrawal
        }
        let deletions = kept.sorted { $0.key.hexEncodedString() < $1.key.hexEncodedString() }.map(\.value)
        return (deletions, byAuthor.sorted { $0.key.hexEncodedString() < $1.key.hexEncodedString() }.map(\.value))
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
}
