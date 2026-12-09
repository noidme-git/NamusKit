import Foundation
import NamusKitCore
import NamusKitIdentity

extension GroupStore {
    // MARK: Groups

    /// The identifiers of the groups the store keeps on file.
    /// The groups whose stored data can be read, oldest first: ``GroupStore/groups()`` without its log of failures,
    /// for the store's own use.
    func readableGroups() throws -> [GroupState] {
        try groupIDs()
            .compactMap { try readableHistory(of: $0)?.state }
            .sorted { ($0.creationDate, $0.id.hexEncodedString()) < ($1.creationDate, $1.id.hexEncodedString()) }
    }

    func groupIDs() throws -> [GroupID] {
        try files.contentsOfDirectory(at: namespace).compactMap { try? GroupID(hexEncoded: $0) }
    }

    /// Whether reading a group saves what settling its keys changed.
    enum KeySaving {
        /// Saves when the store removes expired keys when reading, and logs a failure without throwing: the keys are
        /// dropped from memory either way, and the next read tries again.
        case bestEffort
        /// Saves, and throws a failure.
        case always
    }

    /// The group with `id`, with its keys, read and cached the first time; nil when the store holds none.
    ///
    /// Every read settles the group's keys at the clock's time, so the keys of earlier epochs go once ``Limits`` no
    /// longer keeps them. Unless the store was made not to remove expired keys when reading, it then removes them from
    /// the secret store too: it loads the stored key ring again, merges what settling dropped and the dates it learned
    /// into it, and writes nothing else, so what another store saved before that load stays.
    func held(_ id: GroupID, savingKeys: KeySaving = .bestEffort) throws -> HeldGroup? {
        guard var group = try history(of: id) else { return nil }
        let before: KeyRing
        if keyRingsLoaded.contains(id) {
            before = group.keyRing
        } else {
            before = try loadKeyRing(of: id)
            group.keyRing = before
        }
        group.settleKeys(for: identity.fingerprint, retention: limits.keyRetention, at: currentMilliseconds())
        cache[id] = group
        keyRingsLoaded.insert(id)
        let dropped = group.keyRing.dropped.filter { before.dropped[$0.key] == nil }
        let learned = group.keyRing.learned.filter { before.learned[$0.key] == nil }
        guard !dropped.isEmpty || !learned.isEmpty else { return group }
        guard savingKeys == .always || removesExpiredKeysWhenReading else {
            // Nothing is written, so the next read, or removeExpiredKeys(), loads the stored ring again and settles it.
            log.debug("Left the settled keys of group \(redacted: id) unsaved, for removing expired keys later")
            keyRingsLoaded.remove(id)
            return group
        }
        do {
            var stored = try loadKeyRing(of: id)
            stored.merge(dropped: dropped, learned: learned)
            try secrets.save(StoredGroup.encode(stored), to: secretKey(for: id))
            log.debug("Saved the keys of group \(redacted: id): \(dropped.count) dropped, \(learned.count) learned")
        } catch {
            // The next read loads the stored ring again, settles it and tries again.
            keyRingsLoaded.remove(id)
            guard savingKeys == .bestEffort else { throw error }
            log.warning("Couldn't remove the expired keys of group \(redacted: id): \(error)")
        }
        return group
    }

    /// The key ring stored for the group `id`; an empty one when there's none.
    func loadKeyRing(of id: GroupID) throws -> KeyRing {
        try secrets.load(secretKey(for: id)).map { try StoredGroup.decodeKeyRing($0) } ?? KeyRing()
    }

    /// The group with `id` without reading its keys, cached the first time; nil when the store holds none.
    func history(of id: GroupID) throws -> HeldGroup? {
        if let group = cache[id] {
            return group
        }
        guard let data = try files.load(path(for: id)) else { return nil }
        let history = try StoredGroup.decodeHistory(data, groupID: id, waitingLimit: limits.waitingLimit)
        let group = HeldGroup(history: history)
        cache[id] = group
        log.debug("Read group \(redacted: id) from its file")
        return group
    }

    /// Whether the stored keys of the group `id` can be read; keys already loaded were. A failure to read them that
    /// isn't about the data, as while the device is locked, is thrown.
    func hasReadableKeys(_ id: GroupID) throws -> Bool {
        guard !keyRingsLoaded.contains(id) else { return true }
        do {
            _ = try loadKeyRing(of: id)
            return true
        } catch GroupsError.malformedStoredData, GroupsError.unsupportedVersion {
            log.warning("Group \(redacted: id) has keys that can't be read")
            return false
        }
    }

    /// The group with `id` without its keys, or nil when its stored data can't be read, which is logged.
    func readableHistory(of id: GroupID) throws -> HeldGroup? {
        do {
            return try history(of: id)
        } catch GroupsError.malformedStoredData, GroupsError.unsupportedVersion {
            log.warning("Skipped group \(redacted: id): its stored data can't be read")
            return nil
        }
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
        // Dated by this store's clock alone: the record follows every record it has, so it comes after them in the
        // history's order whatever their dates, and one record's wrong date never spreads to later ones.
        let record = try RecordFormat.make(
            body,
            in: group.id,
            parents: group.history.heads,
            milliseconds: currentMilliseconds(),
            signedBy: identity
        )
        group.insert([record], waitingLimit: limits.waitingLimit, isTrusted: true)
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
        log.info("Rotated the key of group \(redacted: group.id) to epoch \(epoch)")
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
            deliveries.append(try DeliveryFormat.seal(contents, from: identity, to: recipientIdentity))
        }
        return deliveries
    }

    // MARK: Storage

    /// Saves the group's keys and history, then keeps it.
    ///
    /// For a group already on file, the keys go first: keys saved without their history are dropped when the group is
    /// next read, so a failure between the two leaves nothing that matters. For a new group, `isNew`, the history goes
    /// first, and is removed again if the keys fail, so no key is ever kept for a group whose file the store's
    /// ``removeAll()`` can't find.
    func save(_ group: HeldGroup, isNew: Bool = false) throws {
        let keys = StoredGroup.encode(group.keyRing)
        let history = StoredGroup.encode(group.history)
        if isNew {
            try files.save(history, to: path(for: group.id))
            do {
                try secrets.save(keys, to: secretKey(for: group.id))
            } catch {
                log.warning("Took back the history of group \(redacted: group.id): its keys couldn't be saved")
                try? files.remove(path(for: group.id))
                throw error
            }
        } else {
            try secrets.save(keys, to: secretKey(for: group.id))
            try files.save(history, to: path(for: group.id))
        }
        cache[group.id] = group
        keyRingsLoaded.insert(group.id)
        log.debug("Saved group \(redacted: group.id), new: \(isNew)")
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

    /// Whether `namespace` is one name of ASCII letters, digits, `-` or `_`: a directory of the file store and a prefix
    /// of the secret store's keys.
    static func isValidNamespace(_ namespace: String) -> Bool {
        !namespace.isEmpty && namespace.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (scalar.properties.isAlphabetic || scalar.properties.numericType != nil
                || scalar == "-" || scalar == "_")
        }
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

    // MARK: Logging

    /// The level a failure is written at: a warning for input the store turned away, such as a change it doesn't allow
    /// or a message for an epoch it has no key for; an error for stored data that can't be read, and for every error
    /// that isn't the kit's, such as a store that can't be written.
    static func level(of error: any Error) -> LogLevel {
        guard let error = error as? GroupsError, error != .malformedStoredData else { return .error }
        return .warning
    }

    // MARK: Observers

    /// Sends the store's groups to every stream ``updates()`` made. A group that can't be read is left out; when the
    /// stores can't be read at all, nothing is sent this time, and the streams carry on.
    func publish() {
        guard !observers.isEmpty else { return }
        let groups: [GroupState]
        do {
            groups = try readableGroups()
        } catch {
            log.warning("Couldn't list the groups for their observers: \(error)")
            return
        }
        for observer in observers.values {
            observer.yield(groups)
        }
    }

    func removeObserver(_ id: UUID) {
        observers[id] = nil
        log.debug("Ended a stream of updates: \(observers.count) open")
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
