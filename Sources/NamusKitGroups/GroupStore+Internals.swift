import Foundation
import NamusKitCore
import NamusKitIdentity

extension GroupStore {
    // MARK: Groups

    /// The identifiers of the groups the store keeps on file.
    func groupIDs() throws -> [GroupID] {
        try files.contents(of: namespace).compactMap { try? GroupID(hexEncoded: $0) }
    }

    /// The group with `id`, read and cached the first time; nil when the store holds none.
    func held(_ id: GroupID) throws -> HeldGroup? {
        if let group = cache[id] {
            return group
        }
        guard let data = try files.load(path(for: id)) else { return nil }
        let history = try StoredGroup.decodeHistory(
            data,
            groupID: id,
            maximumPendingCount: limits.maximumPendingRecords
        )
        let keyRing = try secrets.load(secretKey(for: id)).map { try StoredGroup.decodeKeyRing($0) } ?? KeyRing()
        var group = HeldGroup(history: history, keyRing: keyRing)
        group.settleKeys(for: identity.fingerprint, retention: limits.keyRetention, at: currentMilliseconds())
        cache[id] = group
        return group
    }

    /// A group the store doesn't hold yet, from records that start with its creation, when they make you a member and
    /// you accept who added you.
    func admit(_ records: [Record], to id: GroupID) throws -> HeldGroup {
        guard let genesis = records.first(where: { $0.id == RecordID(id) }) else { throw GroupsError.groupNotFound }
        var group = HeldGroup(history: try History(genesis: genesis))
        group.insert(records, maximumPendingCount: limits.maximumPendingRecords)
        guard let admission = Self.admission(of: identity.fingerprint, in: group),
              let inviter = group.history.identity(of: admission.author) else {
            throw GroupsError.notAMember
        }
        guard acceptsInvitation(inviter) else { throw GroupsError.invitationDeclined }
        log?.info("Joined group \(redacted: id)")
        return group
    }

    /// The record in effect that last made `member` a member: the creation or an addition; nil when they aren't one.
    static func admission(of member: Fingerprint, in group: HeldGroup) -> Record? {
        guard group.fold.roster.memberIDs.contains(member) else { return nil }
        var admission: Record?
        for id in group.fold.applied {
            guard let record = group.history[id] else { continue }
            switch record.body {
            case .create(_, _, let members) where members.contains(where: { $0.id == member }):
                admission = record
            case .add(let identity, _) where identity.fingerprint == member:
                admission = record
            default:
                break
            }
        }
        return admission
    }

    /// The changes in effect from the one that last made `member` a member on.
    static func changesSinceAdmission(of member: Fingerprint, in group: HeldGroup) -> [Change] {
        guard let admission = admission(of: member, in: group),
              let start = group.fold.applied.firstIndex(of: admission.id) else { return [] }
        return group.fold.applied[start...].compactMap { group.history[$0]?.change }
    }

    // MARK: Making records

    /// Signs a record of `body` that follows every record the group has, and applies it.
    func append(_ body: Record.Body, to group: inout HeldGroup) throws -> Record {
        let parents = group.history.heads
        let latestParent = parents.compactMap { group.history[$0]?.milliseconds }.max() ?? .min
        // Never earlier than what it follows, so the order of the history keeps what this store saw first, first.
        let milliseconds = max(currentMilliseconds(), latestParent == .max ? .max : latestParent + 1)
        let record = try RecordFormat.make(
            body,
            in: group.id,
            parents: parents,
            milliseconds: milliseconds,
            signedBy: identity
        )
        group.insert([record], maximumPendingCount: limits.maximumPendingRecords, isTrusted: true)
        return record
    }

    /// Starts the group's next epoch with a new random key, held by this store.
    func rotateKey(in group: inout HeldGroup) throws -> Record {
        let epoch = group.history.nextEpoch
        let key = SecretKey()
        let commitment = KeyCommitment.make(to: key, groupID: group.id, epoch: epoch)
        let record = try append(.rotateKey(epoch: epoch, commitment: commitment), to: &group)
        group.keyRing.insert(key, for: record.id)
        group.settleKeys(for: identity.fingerprint, retention: limits.keyRetention, at: currentMilliseconds())
        log?.info("Rotated the key of group \(redacted: group.id) to epoch \(epoch)")
        return record
    }

    /// The deliveries of `records`, just made, to everyone they concern but you: the members, with the key of any
    /// rotation among them sealed to them; the members `records` added, with the group's whole history instead; and
    /// those in `before` they took out, so their stores know.
    func deliveries(
        of records: [Record],
        in group: inout HeldGroup,
        before: Set<Fingerprint>
    ) throws -> [Delivery] {
        let after = group.fold.roster.memberIDs
        let rotations = records.filter(\.isRotation)
        var deliveries: [Delivery] = []
        for recipient in before.union(after).subtracting([identity.fingerprint]).sorted() {
            guard let recipientIdentity = group.history.identity(of: recipient) else { continue }
            let isNew = !before.contains(recipient)
            var keys: [EpochKey] = []
            for rotation in rotations where group.recipients(of: rotation.id).contains(recipient) {
                if let key = group.keyRing.key(for: rotation.id) {
                    keys.append(EpochKey(rotation: rotation.id, key: key))
                }
            }
            let contents = DeliveryFormat.Contents(
                groupID: group.id,
                records: isNew ? group.history.orderedRecords.map(\.bytes) : records.map(\.bytes),
                keys: keys
            )
            deliveries.append(try DeliveryFormat.seal(contents, to: recipientIdentity))
        }
        return deliveries
    }

    // MARK: Storage

    /// Saves the group's keys, then its history, then keeps it. Keys saved without their history are dropped when the
    /// group is next read, so a failure between the two leaves nothing that matters.
    func save(_ group: HeldGroup) throws {
        try secrets.save(StoredGroup.encode(group.keyRing), to: secretKey(for: group.id))
        try files.save(StoredGroup.encode(group.history), to: path(for: group.id))
        cache[group.id] = group
        publish()
    }

    /// The file a group's history lives in.
    func path(for id: GroupID) -> String {
        "\(namespace)/\(id.hexEncodedString())"
    }

    /// The secret store's key for a group's keys.
    func secretKey(for id: GroupID) -> String {
        "\(namespace).\(id.hexEncodedString())"
    }

    /// The clock's time in whole milliseconds since 1970.
    func currentMilliseconds() -> Int64 {
        let milliseconds = (now().timeIntervalSince1970 * 1_000).rounded(.down)
        guard milliseconds.isFinite else { return 0 }
        return Int64(exactly: milliseconds) ?? (milliseconds < 0 ? .min : .max)
    }

    /// Sixteen random bytes for a creation record.
    static func randomNonce() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0 ..< RecordFormat.nonceByteCount).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    // MARK: Observers

    /// Sends the store's groups to every stream ``updates()`` made.
    func publish() {
        guard !observers.isEmpty, let groups = try? groups() else { return }
        for observer in observers.values {
            observer.yield(groups)
        }
    }

    func removeObserver(_ id: UUID) {
        observers[id] = nil
    }
}

extension Record.Body {
    /// The name of the record's kind, for logs.
    var name: String {
        switch self {
        case .create: "create"
        case .add: "add"
        case .remove: "remove"
        case .promote: "promote"
        case .demote: "demote"
        case .leave: "leave"
        case .rename: "rename"
        case .rotateKey: "rotate key"
        case .unknown: "unknown"
        }
    }
}
