import Foundation
import NamusKitCore
import NamusKitIdentity

extension GroupStore {
    // MARK: Receiving

    /// Takes a delivery another member's store made for you, and applies the changes it carries.
    ///
    /// A delivery is signed by its sender, and the store takes it only from someone who is a member of its group
    /// before or after its changes. Changes whose earlier changes haven't arrived wait for them; the report says so,
    /// and the app can ask a member for the group's history. A change that doesn't follow the group's rules changes
    /// nothing. When the changes leave the group's key with the wrong members and you're the admin who ranks first, the
    /// store rotates the key: deliver the report's deliveries.
    ///
    /// A delivery that makes you a member, of a group the store doesn't hold or of one you'd left, isn't kept: the
    /// report's ``Report/invitation`` holds it until you ``accept(_:)`` it.
    ///
    /// - Throws: ``GroupsError/authenticationFailed`` if the delivery wasn't sealed to you, was changed, or its
    ///   sender's signature doesn't check out; ``GroupsError/malformedData`` or ``GroupsError/unsupportedVersion`` if
    ///   it doesn't parse; ``GroupsError/senderNotAMember`` if its sender isn't in the group; and for a group the store
    ///   doesn't hold, ``GroupsError/groupNotFound`` if the delivery doesn't start with its creation and
    ///   ``GroupsError/notAMember`` if it doesn't make you a member.
    public func receive(_ data: Data) throws -> Report {
        try receive(data, accepting: false)
    }

    /// Joins the group of an invitation ``receive(_:)`` reported: keeps the group, takes its keys, and applies its
    /// changes.
    ///
    /// Accepting an invitation twice, or one to a group you've joined since, changes nothing more.
    ///
    /// - Throws: What ``receive(_:)`` throws for the delivery the invitation came in; ``GroupsError/malformedData``
    ///   for an invitation an app made itself.
    public func accept(_ invitation: Invitation) throws -> Report {
        try receive(invitation.data, accepting: true)
    }

    /// Takes a delivery; when it makes you a member again or anew, keeps it only when `accepting`.
    private func receive(_ data: Data, accepting: Bool) throws -> Report {
        let (contents, sender) = try DeliveryFormat.open(data, with: identity)
        let records = try decodeRecords(in: contents)
        let ownID = identity.fingerprint
        let known = try held(contents.groupID)
        var group: HeldGroup
        if let known {
            group = known
        } else {
            guard let genesis = records.first(where: { $0.id == RecordID(contents.groupID) }) else {
                throw GroupsError.groupNotFound
            }
            group = HeldGroup(history: try History(genesis: genesis))
        }
        let membersBefore = known?.fold.roster.memberIDs ?? []
        let appliedBefore = known?.fold.applied ?? []
        group.insert(records, waitingLimit: limits.waitingLimit)
        let membersAfter = group.fold.roster.memberIDs
        guard membersBefore.contains(sender.fingerprint) || membersAfter.contains(sender.fingerprint) else {
            log.notice("Ignored a delivery from someone outside group \(redacted: contents.groupID)")
            throw GroupsError.senderNotAMember
        }
        guard known != nil || membersAfter.contains(ownID) else { throw GroupsError.notAMember }
        let isJoining = !membersBefore.contains(ownID) && membersAfter.contains(ownID)
        if isJoining {
            guard accepting else { return try invitation(to: group, in: data) }
            log.info("Joined group \(redacted: contents.groupID)")
        }
        for epochKey in contents.keys {
            group.keyRing.receive(epochKey.key, for: epochKey.rotation, maximumPendingCount: limits.maximumPendingKeys)
        }
        group.settleKeys(for: ownID, retention: limits.keyRetention, at: currentMilliseconds())
        let effects = isJoining
            ? (changes: Self.changesSinceAdmission(of: ownID, in: group), revokedChanges: [])
            : Self.changes(in: group, since: appliedBefore)
        var changes = effects.changes
        var deliveries: [Delivery] = []
        if let rotation = try rotateKeyIfFirstAdmin(in: &group) {
            changes += [rotation.record].compactMap(\.change)
            deliveries = rotation.deliveries
        }
        try save(group, isNew: known == nil)
        return Report(
            state: group.state,
            changes: changes,
            revokedChanges: effects.revokedChanges,
            deliveries: deliveries,
            isMissingChanges: !group.history.pending.isEmpty
        )
    }

    /// The changes that came into effect in `group` since the records `appliedBefore` were, and those of them no
    /// longer in effect, each in the order they apply.
    private static func changes(
        in group: HeldGroup,
        since appliedBefore: [RecordID]
    ) -> (changes: [Change], revokedChanges: [Change]) {
        let applied = group.fold.appliedIDs
        let wasApplied = Set(appliedBefore)
        let history = group.history
        return (
            group.fold.applied.filter { !wasApplied.contains($0) }.compactMap { history[$0]?.change },
            appliedBefore.filter { !applied.contains($0) }.compactMap { history[$0]?.change }
        )
    }

    /// The report of a delivery in `data` that makes you a member of `group`, which the store doesn't keep.
    private func invitation(to group: HeldGroup, in data: Data) throws -> Report {
        guard let admission = Self.admission(of: identity.fingerprint, in: group),
              let inviter = group.history.identity(of: admission.author) else {
            throw GroupsError.notAMember
        }
        return Report(
            state: group.state,
            changes: Self.changesSinceAdmission(of: identity.fingerprint, in: group),
            deliveries: [],
            isMissingChanges: !group.history.pending.isEmpty,
            invitation: Invitation(state: group.state, inviter: inviter, data: data)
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
            log.warning("Skipped records that don't parse, for group \(redacted: contents.groupID)")
        }
        return records
    }

    /// Rotates the group's key when it's held by the wrong members and you're the admin who ranks first, so one
    /// member does it rather than each. A group whose history holds a critical change a newer version made is left as
    /// it is.
    ///
    /// - Returns: The rotation and its deliveries, or nil when there's nothing to do.
    private func rotateKeyIfFirstAdmin(in group: inout HeldGroup) throws -> (record: Record, deliveries: [Delivery])? {
        guard group.fold.roster.seniorAdmin == identity.fingerprint, !group.fold.requiresNewerVersion,
              group.needsKeyRotation() else { return nil }
        let members = group.fold.roster.memberIDs
        let rotation = try rotateKey(in: &group)
        return (rotation, try deliveries(of: [rotation], in: &group, before: members))
    }

    /// Makes a delivery of a group's whole history to one of its members, with the keys of the epochs they may read
    /// that this store still keeps: the answer to a member whose report says ``Report/isMissingChanges``, or who lacks
    /// a key.
    ///
    /// It carries every change in the group's history, so it grows with the group's age; and it carries only the
    /// keys of epochs whose key was sealed to that member, never those from before they joined.
    ///
    /// - Parameters:
    ///   - id: The group.
    ///   - member: The member to deliver it to.
    /// - Throws: ``GroupsError/groupNotFound`` if the store holds no such group, ``GroupsError/notAMember`` if you're
    ///   not in it, and ``GroupsError/memberNotFound`` if they're not in it.
    public func makeHistoryDelivery(of id: GroupID, to member: Fingerprint) throws -> Delivery {
        guard var group = try held(id) else { throw GroupsError.groupNotFound }
        guard group.fold.roster.memberIDs.contains(identity.fingerprint) else { throw GroupsError.notAMember }
        guard group.fold.roster.memberIDs.contains(member), let recipient = group.history.identity(of: member) else {
            throw GroupsError.memberNotFound
        }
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
        return try DeliveryFormat.seal(contents, from: identity, to: recipient)
    }
}
