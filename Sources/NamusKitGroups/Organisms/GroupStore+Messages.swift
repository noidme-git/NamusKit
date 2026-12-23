import Foundation
import NamusKitCore
import NamusKitIdentity

extension GroupStore {
    // MARK: Messages

    /// Seals `content` for the members of a group, under the current epoch's key, signed by you.
    ///
    /// Send the data to the group's members over any transport; their stores open it with ``open(_:)``. Only the
    /// group's identifier, the epoch and an identifier of its key can be read without the key.
    ///
    /// - Throws: ``GroupsError/groupNotFound`` if the store holds no such group, ``GroupsError/notAMember`` if you're
    ///   not in it, ``GroupsError/keyRotationNeeded`` if the current key isn't held by exactly the members, or isn't
    ///   held by you: apply ``Change/Edit/rotateKey``, deliver what it returns, and seal again; and
    ///   ``GroupsError/unsupportedVersion`` while the group's history holds a critical change a newer version made.
    public func seal(_ content: Data, in id: GroupID) throws -> Data {
        do {
            guard var group = try held(id) else { throw GroupsError.groupNotFound }
            guard group.fold.roster.memberIDs.contains(identity.fingerprint) else { throw GroupsError.notAMember }
            guard !group.fold.requiresNewerVersion else { throw GroupsError.unsupportedVersion }
            let sealingKey = group.sealingKey()
            cache[id] = group
            guard let sealingKey else { throw GroupsError.keyRotationNeeded }
            let sealed = try MessageFormat.seal(
                content,
                groupID: id,
                epoch: sealingKey.rotation.epoch,
                key: sealingKey.key,
                signedBy: identity
            )
            log.debug("Sealed a message in group \(redacted: id) at epoch \(sealingKey.rotation.epoch)")
            return sealed
        } catch {
            log.write("Couldn't seal a message in group \(redacted: id): \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Opens a message of one of the store's groups, and checks who sent it.
    ///
    /// The sender signed it, and held the key that sealed it. They may have left the group, or been taken out, since:
    /// messages can arrive late, and the store keeps the keys of recent epochs for them (see ``Limits``). Such a
    /// message opens only for ``Limits/formerMemberGrace`` after this store learned they were out, by its own clock:
    /// one they sent before, arriving late, still opens, and one they make later, under a key they kept, doesn't.
    ///
    /// - Throws: ``GroupsError/malformedData`` or ``GroupsError/unsupportedVersion`` if it doesn't parse;
    ///   ``GroupsError/groupNotFound`` if the store holds no such group; ``GroupsError/authenticationFailed`` if it was
    ///   changed, or its signature or sender doesn't check out; ``GroupsError/senderNotAMember`` if its sender left
    ///   or was taken out longer ago than ``Limits/formerMemberGrace``; ``GroupsError/notAMember`` if you're not in
    ///   the group and hold no key for it; ``GroupsError/unknownEpoch`` if its key may still come; and
    ///   ``GroupsError/epochTooOld`` if it never will.
    public func open(_ data: Data) throws -> GroupMessage {
        let header: MessageFormat.Header
        do {
            header = try MessageFormat.header(of: data)
        } catch {
            log.warning("Turned away a message that didn't parse: \(error)")
            throw error
        }
        do {
            return try open(data, header: header)
        } catch {
            let group = header.groupID
            log.write("Couldn't open a message in group \(redacted: group): \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Whether the group with `id` takes in a message `sender` sends now, by the same rule ``open(_:)`` applies to a
    /// message it opens: they're a member, or this store learned less than ``Limits/formerMemberGrace`` ago, by its own
    /// clock, that they left or were taken out.
    ///
    /// For messages sealed some other way than ``seal(_:in:)``, such as to each member in turn, so a messenger takes in
    /// what a group's members send by the group's own membership. False for a group the store doesn't hold.
    ///
    /// A member is admitted from the group's history alone, which ``load(_:)`` reads too, so also while the keys can't
    /// be read, as on a locked device. Only someone out of the group needs the keys, which keep when this store learned
    /// they left.
    public func admitsMessage(from sender: Fingerprint, in id: GroupID) throws -> Bool {
        do {
            guard let history = try history(of: id) else { return false }
            guard !history.fold.roster.memberIDs.contains(sender) else { return true }
            guard history.fold.departures[sender] != nil, let group = try held(id) else { return false }
            return group.admitsMessage(
                from: sender,
                grace: limits.formerMemberGraceMilliseconds,
                at: currentMilliseconds()
            )
        } catch {
            log.write("Couldn't check a sender in group \(redacted: id): \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Opens a message whose header parsed.
    private func open(_ data: Data, header: MessageFormat.Header) throws -> GroupMessage {
        guard var group = try held(header.groupID) else { throw GroupsError.groupNotFound }
        defer { cache[header.groupID] = group }
        if let held = group.key(withID: header.keyID, at: header.epoch) {
            let opened = try MessageFormat.open(data, header: header, key: held.key)
            guard let sender = group.history.identity(of: opened.sender),
                  sender.verifyingKey.isValidSignature(opened.signature, for: opened.signedBytes),
                  group.recipients(of: held.rotation.id).contains(opened.sender) else {
                throw GroupsError.authenticationFailed
            }
            let grace = limits.formerMemberGraceMilliseconds
            guard group.admitsMessage(from: opened.sender, grace: grace, at: currentMilliseconds()) else {
                log.debug("Turned away a message in group \(redacted: header.groupID) from someone out of it")
                throw GroupsError.senderNotAMember
            }
            log.debug("Opened a message in group \(redacted: header.groupID) at epoch \(header.epoch)")
            return GroupMessage(groupID: header.groupID, epoch: header.epoch, sender: sender, content: opened.content)
        }
        if group.keyRing.hasDropped(header.keyID) {
            throw GroupsError.epochTooOld
        }
        let ownID = identity.fingerprint
        guard group.fold.roster.memberIDs.contains(ownID) else { throw GroupsError.notAMember }
        if header.epoch > group.fold.roster.currentRotation?.epoch ?? 0 {
            throw GroupsError.unknownEpoch
        }
        let retained = group.retainedRotations(limits.keyRetention, at: currentMilliseconds())
        if group.mayYetHoldKey(at: header.epoch, for: ownID, retained: retained) {
            throw GroupsError.unknownEpoch
        }
        throw GroupsError.epochTooOld
    }
}
