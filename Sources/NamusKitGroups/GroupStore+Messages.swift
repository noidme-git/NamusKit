import Foundation
import NamusKitCore
import NamusKitIdentity

extension GroupStore {
    // MARK: Messages

    /// Seals `content` for the members of a group, under the current epoch's key, signed by you.
    ///
    /// Send the data to the group's members over any transport; their stores open it with ``open(_:)``. Only the
    /// group's identifier and the epoch can be read without the key.
    ///
    /// - Throws: ``GroupsError/groupNotFound`` if the store holds no such group, ``GroupsError/notAMember`` if you're
    ///   not in it, and ``GroupsError/keyRotationNeeded`` if the current key isn't held by exactly the members, or
    ///   isn't held by you: apply ``Change/Kind/rotateKey``, deliver what it returns, and seal again.
    public func seal(_ content: Data, in id: GroupID) throws -> Data {
        guard var group = try held(id) else { throw GroupsError.groupNotFound }
        guard group.fold.roster.memberIDs.contains(identity.fingerprint) else { throw GroupsError.notAMember }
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
    /// The sender signed it, and held the key of its epoch. They may have left the group since: messages can arrive
    /// late, and the store keeps the keys of recent epochs for them (see ``Limits``).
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
        let retained = limits.keyRetention.retainedRotations(in: group.fold, at: currentMilliseconds())
        let candidates = group.keys(at: header.epoch).filter { retained.contains($0.rotation.id) }
        for candidate in candidates {
            guard let opened = try? MessageFormat.open(data, header: header, key: candidate.key) else { continue }
            guard let sender = group.history.identity(of: opened.sender),
                  sender.verifyingKey.isValidSignature(opened.signature, for: opened.signedBytes),
                  group.recipients(of: candidate.rotation.id).contains(opened.sender) else {
                throw GroupsError.authenticationFailed
            }
            return GroupMessage(groupID: header.groupID, epoch: header.epoch, sender: sender, content: opened.content)
        }
        guard candidates.isEmpty else { throw GroupsError.authenticationFailed }
        let ownID = identity.fingerprint
        guard group.fold.roster.memberIDs.contains(ownID) else { throw GroupsError.notAMember }
        if header.epoch > group.fold.roster.currentRotation?.epoch ?? 0 {
            throw GroupsError.unknownEpoch
        }
        if group.mayYetHoldKey(at: header.epoch, for: ownID, retained: retained) {
            throw GroupsError.unknownEpoch
        }
        throw GroupsError.epochTooOld
    }
}
