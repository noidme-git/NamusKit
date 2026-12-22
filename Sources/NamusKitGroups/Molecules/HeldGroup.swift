import Foundation
import NamusKitIdentity

/// A group a store holds: its history, what the history adds up to, and the keys of its epochs this store has.
struct HeldGroup: Sendable {
    /// The group's history.
    private(set) var history: History
    /// What the history adds up to.
    private(set) var fold: Fold
    /// The keys of its epochs this store holds.
    var keyRing: KeyRing
    /// Who each rotation sealed its key to, by rotation. A rotation's recipients depend only on the records it follows,
    /// which never change, so they're worked out once.
    private var recipientCache: [RecordID: Set<Fingerprint>] = [:]

    /// Holds a group with `history` and the keys in `keyRing`.
    init(history: History, keyRing: KeyRing = KeyRing()) {
        self.history = history
        fold = Fold(history)
        self.keyRing = keyRing
    }

    /// The group's identifier.
    var id: GroupID {
        history.groupID
    }

    /// The group as the app sees it.
    var state: GroupState {
        GroupState(id: id, roster: fold.roster)
    }

    /// Adds records to the history, and applies those that join.
    ///
    /// - Returns: The identifiers of the records that joined.
    @discardableResult
    mutating func insert(_ records: [Record], waitingLimit: WaitingLimit, isTrusted: Bool = false) -> [RecordID] {
        let joined = history.insert(records, waitingLimit: waitingLimit, isTrusted: isTrusted)
        if !joined.isEmpty {
            fold = Fold(history)
        }
        return joined
    }

    // MARK: Epochs

    /// The members a rotation sealed its key to: the members as they were in the records the rotation follows.
    mutating func recipients(of rotation: RecordID) -> Set<Fingerprint> {
        if let recipients = recipientCache[rotation] {
            return recipients
        }
        let ancestors = history.ancestors(of: rotation)
        let earlier = history.orderedRecords.filter { ancestors.contains($0.id) }
        let recipients = Fold(earlier, in: history).roster.memberIDs
        recipientCache[rotation] = recipients
        return recipients
    }

    /// Whether the current epoch's key is held by anyone other than the members, or not by all of them: someone left
    /// or was taken out without a new key, or changes made at the same time left the key with the wrong members.
    mutating func needsKeyRotation() -> Bool {
        guard let current = fold.roster.currentRotation else { return true }
        return recipients(of: current.id) != fold.roster.memberIDs
    }

    /// The current epoch's rotation and key, when messages may be sealed with it: it's held by exactly the members,
    /// and this store holds it.
    mutating func sealingKey() -> (rotation: Rotation, key: SecretKey)? {
        guard let current = fold.roster.currentRotation, !needsKeyRotation(),
              let key = keyRing.key(for: current.id) else { return nil }
        return (current, key)
    }

    /// The rotation in effect that started `epoch` whose key this store holds and has the identifier `keyID`, with
    /// the key.
    func key(withID keyID: KeyID, at epoch: UInt64) -> (rotation: Rotation, key: SecretKey)? {
        let rotations = fold.rotations.values.filter { $0.epoch == epoch }
        guard let found = keyRing.key(withID: keyID, among: rotations.map(\.id)),
              let rotation = fold.rotations[found.rotation] else { return nil }
        return (rotation, found.key)
    }

    /// The rotations whose keys the store keeps now, at `milliseconds` since 1970.
    func retainedRotations(_ retention: KeyRetention, at milliseconds: Int64) -> Set<RecordID> {
        retention.retainedRotations(in: fold, learned: keyRing.learned, at: milliseconds)
    }

    /// Whether `member` may yet get the key of `epoch`: a rotation in effect started it, it's sealed to them, and its
    /// key is one the store keeps now. When it isn't, a message of that epoch can never be opened here.
    mutating func mayYetHoldKey(at epoch: UInt64, for member: Fingerprint, retained: Set<RecordID>) -> Bool {
        let rotations = fold.rotations.values.filter { $0.epoch == epoch && retained.contains($0.id) }
        return rotations.contains { recipients(of: $0.id).contains(member) }
    }

    /// Notes when the store learned of each rotation and each departure in effect; takes the keys that came for
    /// rotations now in effect, when they match their rotation's commitment and the rotation sealed them to `member`;
    /// drops the keys of rotations not in effect or no longer kept; and keeps waiting only the keys whose rotation
    /// waits in the history.
    ///
    /// A key always travels with its rotation, so one whose rotation neither joined nor waits names a rotation that
    /// doesn't exist, or one the history had no room to keep waiting, which comes again with its key when a member
    /// sends the history. Dropping it keeps made-up keys from holding the waiting keys' places for good.
    mutating func settleKeys(for member: Fingerprint, retention: KeyRetention, at milliseconds: Int64) {
        keyRing.learn(Array(fold.rotations.keys) + fold.departures.values, at: milliseconds)
        let waitingIDs = Set(history.pending.map(\.id))
        var stillPending: [EpochKey] = []
        for candidate in keyRing.pending {
            if fold.appliedIDs.contains(candidate.rotation) {
                if keyRing.key(for: candidate.rotation) == nil, isKey(candidate.key, of: candidate.rotation),
                   recipients(of: candidate.rotation).contains(member) {
                    keyRing.insert(candidate.key, for: candidate.rotation)
                }
            } else if waitingIDs.contains(candidate.rotation) {
                stillPending.append(candidate)
            }
        }
        keyRing.replacePending(with: stillPending)
        keyRing.retain(retainedRotations(retention, at: milliseconds))
    }

    /// Whether a message `sender` signed may open at `milliseconds` since 1970: they're a member, or this store
    /// learned less than `grace` milliseconds before, by its own clock, that they left or were taken out, so a message
    /// they sent before arrives late and still opens, while one they make later under a key they kept doesn't.
    func admitsMessage(from sender: Fingerprint, grace: Int64, at milliseconds: Int64) -> Bool {
        guard !fold.roster.memberIDs.contains(sender) else { return true }
        guard let departure = fold.departures[sender] else { return false }
        let learned = keyRing.learned[departure] ?? milliseconds
        let (elapsed, overflowed) = milliseconds.subtractingReportingOverflow(learned)
        // Only dates far apart overflow: then the sign of the true difference decides.
        guard !overflowed else { return learned > milliseconds }
        return elapsed < grace
    }

    /// Whether `key` is the key the rotation record `rotation` commits to.
    func isKey(_ key: SecretKey, of rotation: RecordID) -> Bool {
        guard case .rotateKey(let epoch, let commitment)? = history[rotation]?.body else { return false }
        return KeyCommitment.make(to: key, groupID: id, epoch: epoch) == commitment
    }
}
