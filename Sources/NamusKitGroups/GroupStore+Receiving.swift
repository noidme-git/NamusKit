import Foundation
import NamusKitCore
import NamusKitIdentity

extension GroupStore {
    // MARK: Receiving

    /// Takes a delivery another member's store made for you, and applies the changes it carries.
    ///
    /// Records whose earlier records haven't arrived wait for them; the report says so, and the app can ask a member
    /// for the group's records. A record that doesn't follow the group's rules changes nothing. When the changes leave
    /// the group's key with the wrong members and you're the admin who ranks first, the store rotates the key: deliver
    /// the report's deliveries.
    ///
    /// - Throws: ``GroupsError/authenticationFailed`` if the delivery wasn't sealed to you or was changed;
    ///   ``GroupsError/malformedData`` or ``GroupsError/unsupportedVersion`` if it doesn't parse; for a group the
    ///   store doesn't hold, ``GroupsError/groupNotFound`` if the delivery doesn't start with its creation,
    ///   ``GroupsError/notAMember`` if it doesn't make you a member, and ``GroupsError/invitationDeclined`` if
    ///   `acceptsInvitation` refuses the member who added you.
    public func receive(_ data: Data) throws -> Report {
        let contents = try DeliveryFormat.open(data, with: identity)
        let records = try decodeRecords(in: contents)
        var group: HeldGroup
        var changes: [Change]
        if var known = try held(contents.groupID) {
            let appliedBefore = known.fold.appliedIDs
            known.insert(records, maximumPendingCount: limits.maximumPendingRecords)
            let history = known.history
            changes = known.fold.applied
                .filter { !appliedBefore.contains($0) }
                .compactMap { history[$0]?.change }
            group = known
        } else {
            group = try admit(records, to: contents.groupID)
            changes = Self.changesSinceAdmission(of: identity.fingerprint, in: group)
        }
        for epochKey in contents.keys {
            group.keyRing.receive(
                epochKey.key,
                for: epochKey.rotation,
                maximumPendingCount: limits.maximumPendingRecords
            )
        }
        group.settleKeys(for: identity.fingerprint, retention: limits.keyRetention, at: currentMilliseconds())
        var deliveries: [Delivery] = []
        if let rotation = try rotateKeyIfFirstAdmin(in: &group) {
            changes += [rotation.record].compactMap(\.change)
            deliveries = rotation.deliveries
        }
        try save(group)
        return Report(
            state: group.state,
            changes: changes,
            deliveries: deliveries,
            isMissingRecords: !group.history.pending.isEmpty
        )
    }

    /// The records a delivery carries, skipping any that don't parse.
    ///
    /// - Throws: The error of the first record that doesn't parse, when none does.
    private func decodeRecords(in contents: DeliveryFormat.Contents) throws(GroupsError) -> [Record] {
        var records: [Record] = []
        var firstError: GroupsError?
        for bytes in contents.records {
            do {
                records.append(try RecordFormat.decode(bytes))
            } catch {
                firstError = firstError ?? error
            }
        }
        if records.isEmpty, let firstError { throw firstError }
        if firstError != nil {
            log?.warning("Skipped records that don't parse, for group \(redacted: contents.groupID)")
        }
        return records
    }

    /// Rotates the group's key when it's held by the wrong members and you're the admin who ranks first, so one
    /// member does it rather than each.
    ///
    /// - Returns: The rotation and its deliveries, or nil when there's nothing to do.
    private func rotateKeyIfFirstAdmin(in group: inout HeldGroup) throws -> (record: Record, deliveries: [Delivery])? {
        guard group.fold.roster.seniorAdmin == identity.fingerprint, group.needsKeyRotation() else { return nil }
        let members = group.fold.roster.memberIDs
        let rotation = try rotateKey(in: &group)
        return (rotation, try deliveries(of: [rotation], in: &group, before: members))
    }

    /// A delivery of a group's whole history to one of its members, with the keys of the epochs they may read that
    /// this store still keeps: for a member whose store is missing records, or a key.
    ///
    /// - Parameters:
    ///   - id: The group.
    ///   - member: The member to deliver it to.
    /// - Throws: ``GroupsError/groupNotFound`` if the store holds no such group, ``GroupsError/notAMember`` if you're
    ///   not in it, and ``GroupsError/memberNotFound`` if they're not in it.
    public func delivery(of id: GroupID, to member: Fingerprint) throws -> Delivery {
        guard var group = try held(id) else { throw GroupsError.groupNotFound }
        guard group.fold.roster.memberIDs.contains(identity.fingerprint) else { throw GroupsError.notAMember }
        guard group.fold.roster.memberIDs.contains(member), let recipient = group.history.identity(of: member) else {
            throw GroupsError.memberNotFound
        }
        group.settleKeys(for: identity.fingerprint, retention: limits.keyRetention, at: currentMilliseconds())
        var keys: [EpochKey] = []
        let newestFirst = group.fold.rotations.values.sorted { $0.isNewer(than: $1) }
        for rotation in newestFirst where keys.count < DeliveryFormat.maximumKeyCount {
            guard let key = group.keyRing.key(for: rotation.id), group.recipients(of: rotation.id).contains(member)
            else { continue }
            keys.append(EpochKey(rotation: rotation.id, key: key))
        }
        let contents = DeliveryFormat.Contents(
            groupID: id,
            records: group.history.orderedRecords.map(\.bytes),
            keys: keys
        )
        cache[id] = group
        return try DeliveryFormat.seal(contents, to: recipient)
    }
}
