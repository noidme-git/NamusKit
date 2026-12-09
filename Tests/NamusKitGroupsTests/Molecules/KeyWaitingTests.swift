import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

/// Keys that arrive before their rotation can join the history: which wait, and which one the store takes.
struct KeyWaitingTests {
    let creator = Identity()
    let member = newMember()
    let retention = KeyRetention(maximumPreviousEpochs: 3, previousEpochLifetimeMilliseconds: .max)

    /// A group whose rotation waits for a rename that hasn't arrived.
    struct WaitingRotation {
        /// The group, holding the rotation but not the rename.
        let group: HeldGroup
        /// The rename the rotation follows.
        let rename: Record
        /// The rotation.
        let rotation: Record
    }

    /// A group whose rotation, with the key `key`, waits for a rename that hasn't arrived.
    func groupWaitingForRename(key: SecretKey) throws -> WaitingRotation {
        let creation = try Records.creation(by: creator, others: [member.member])
        let rename = try Records.make(.rename("Bouldering"), by: creator, after: [creation], at: 2_000)
        let rotation = try Records.rotation(by: creator, after: [rename], epoch: 1, key: key, at: 3_000)
        var group = HeldGroup(history: try History(genesis: creation))
        group.insert([rotation], waitingLimit: .generous)
        #expect(group.history.pending.map(\.id) == [rotation.id])
        return WaitingRotation(group: group, rename: rename, rotation: rotation)
    }

    @Test("A wrong key that arrives first doesn't keep out the right one that arrives later")
    func takesTheKeyMatchingTheCommitment() throws {
        let key = SecretKey()
        let waiting = try groupWaitingForRename(key: key)
        let rotation = waiting.rotation
        var group = waiting.group

        group.keyRing.receive(SecretKey(), for: rotation.id, maximumPendingCount: 64)
        group.keyRing.receive(key, for: rotation.id, maximumPendingCount: 64)
        group.settleKeys(for: member.identity.fingerprint, retention: retention, at: 4_000)
        #expect(group.keyRing.pending.count == 2)
        #expect(group.keyRing.key(for: rotation.id) == nil)

        group.insert([waiting.rename], waitingLimit: .generous)
        group.settleKeys(for: member.identity.fingerprint, retention: retention, at: 5_000)

        #expect(group.keyRing.key(for: rotation.id)?.rawRepresentation == key.rawRepresentation)
        #expect(group.keyRing.pending.isEmpty)
    }

    @Test("Keys past the limits are ignored, and never push out the keys already waiting")
    func ignoresKeysPastTheLimits() throws {
        let key = SecretKey()
        let waiting = try groupWaitingForRename(key: key)
        let rotation = waiting.rotation
        var group = waiting.group
        let first = (0 ..< KeyRing.maximumCandidatesPerRotation).map { _ in SecretKey() }

        for candidate in first + [key] {
            group.keyRing.receive(candidate, for: rotation.id, maximumPendingCount: 64)
        }
        #expect(group.keyRing.pending.map(\.key.rawRepresentation) == first.map(\.rawRepresentation))

        let other = try groupWaitingForRename(key: key)
        var small = other.group
        small.keyRing.receive(first[0], for: other.rotation.id, maximumPendingCount: 1)
        small.keyRing.receive(key, for: other.rotation.id, maximumPendingCount: 1)
        #expect(small.keyRing.pending.map(\.key.rawRepresentation) == [first[0].rawRepresentation])
    }

    @Test("A key whose rotation neither joined nor waits is dropped, so made-up keys can't hold the places for good")
    func dropsKeysOfRotationsThatDontWait() throws {
        let key = SecretKey()
        let waiting = try groupWaitingForRename(key: key)
        let rotation = waiting.rotation
        var group = waiting.group
        let madeUp = try Records.rotation(by: member.identity, after: [waiting.rename], epoch: 7, at: 3_000)

        group.keyRing.receive(SecretKey(), for: madeUp.id, maximumPendingCount: 1)
        group.settleKeys(for: member.identity.fingerprint, retention: retention, at: 4_000)
        #expect(group.keyRing.pending.isEmpty)

        group.keyRing.receive(key, for: rotation.id, maximumPendingCount: 1)
        group.settleKeys(for: member.identity.fingerprint, retention: retention, at: 4_000)
        #expect(group.keyRing.pending.map(\.rotation) == [rotation.id])
    }
}
