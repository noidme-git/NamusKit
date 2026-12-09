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
        guard var group = try held(id) else { throw GroupsError.groupNotFound }
        guard group.fold.roster.memberIDs.contains(identity.fingerprint) else { throw GroupsError.notAMember }
        guard !group.fold.requiresNewerVersion else { throw GroupsError.unsupportedVersion }
        let sealingKey = group.sealingKey()
        cache[id] = group
        guard let sealingKey else { throw GroupsError.keyRotationNeeded }
        return try MessageFormat.seal(
            content,
            groupID: id,
            epoch: sealingKey.rotation.epoch,
            key: sealingKey.key,
            signedBy: identity
        )
    }

    /// Opens a message of one of the store's groups, and checks who sent it.
    ///
    /// The sender signed it, and held the key that sealed it. They may have left the group, or been taken out, since:
    /// messages can arrive late, and the store keeps the keys of recent epochs for them (see ``Limits``). Such a
    /// message opens like any other: check `state.member(message.sender.fingerprint)` if it matters whether the sender
    /// is still in the group.
    ///
    /// - Throws: ``GroupsError/malformedData`` or ``GroupsError/unsupportedVersion`` if it doesn't parse;
    ///   ``GroupsError/groupNotFound`` if the store holds no such group; ``GroupsError/authenticationFailed`` if it was
    ///   changed, or its signature or sender doesn't check out; ``GroupsError/notAMember`` if you're not in the group
    ///   and hold no key for it; ``GroupsError/unknownEpoch`` if its key may still come; and
    ///   ``GroupsError/epochTooOld`` if it never will.
    public func open(_ data: Data) throws -> GroupMessage {
        let header = try MessageFormat.header(of: data)
        guard var group = try held(header.groupID) else { throw GroupsError.groupNotFound }
        defer { cache[header.groupID] = group }
        if let held = group.key(withID: header.keyID, at: header.epoch) {
            let opened = try MessageFormat.open(data, header: header, key: held.key)
            guard let sender = group.history.identity(of: opened.sender),
                  sender.verifyingKey.isValidSignature(opened.signature, for: opened.signedBytes),
                  group.recipients(of: held.rotation.id).contains(opened.sender) else {
                throw GroupsError.authenticationFailed
            }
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
