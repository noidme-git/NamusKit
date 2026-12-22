import CryptoKit
import Foundation
import NamusKitIdentity

/// What a rotation record says about its key without revealing it: SHA-256 over the label `group-key-commitment-v1`,
/// the group's identifier, the epoch as eight big-endian bytes, then the key's 32 bytes.
///
/// Each member checks the key that reached them against it, so a rotation's author can't give members different keys
/// for one epoch, and nobody can pass a key off as another group's or epoch's.
enum KeyCommitment {
    /// The length of a commitment.
    static let byteCount = 32
    /// What the commitment hashes first.
    static let label = Data("group-key-commitment-v1".utf8)

    /// The commitment to `key` as the key of `epoch` in `groupID`.
    static func make(to key: SecretKey, groupID: GroupID, epoch: UInt64) -> Data {
        var hash = SHA256()
        hash.update(data: label)
        hash.update(data: groupID.rawRepresentation)
        hash.update(data: RecordFormat.bigEndian(epoch))
        hash.update(data: key.rawRepresentation)
        return Data(hash.finalize())
    }
}

/// The public name of an epoch's key, which a message's header carries so a reader knows exactly which key sealed it:
/// the first 16 bytes of the key HKDF-SHA256 derives from it with the info `group-message-key-id-v1`. It reveals
/// nothing about the key, and changes with every rotation.
struct KeyID: Sendable, Hashable {
    /// The length of an identifier.
    static let byteCount = 16
    /// The HKDF info that derives it.
    static let info = Data("group-message-key-id-v1".utf8)

    /// Its 16 bytes.
    let rawRepresentation: Data

    /// The identifier of `key`.
    init(of key: SecretKey) {
        rawRepresentation = Data(key.derivedKey(info: Self.info).rawRepresentation.prefix(Self.byteCount))
    }

    /// An identifier from its bytes; nil unless there are 16.
    init?(rawRepresentation: Data) {
        guard rawRepresentation.count == Self.byteCount else { return nil }
        self.rawRepresentation = Data(rawRepresentation)
    }
}

/// A key and the rotation that started its epoch.
struct EpochKey: Sendable {
    /// The rotation record.
    let rotation: RecordID
    /// The epoch's key.
    let key: SecretKey
}

/// The keys of a group's epochs a store holds, by the rotation that started each; keys that came before their rotation
/// did; when the store learned of each rotation, and each departure, in effect; and the identifiers of the keys it
/// dropped.
///
/// The ring only stores: ``HeldGroup/settleKeys(for:retention:at:)`` decides which keys it takes and keeps.
struct KeyRing: Sendable, Equatable {
    /// The most keys kept waiting for one rotation, so a wrong key sent first can't keep the right one out.
    static let maximumCandidatesPerRotation = 4

    /// The keys of rotations in effect.
    private(set) var keys: [RecordID: SecretKey] = [:]

    /// Keys that came in deliveries and aren't checked yet, because their rotation waits for earlier changes, oldest
    /// first.
    private(set) var pending: [EpochKey] = []

    /// When this store learned of each rotation in effect, and of each record in effect that took a member out, in
    /// milliseconds since 1970 by its own clock.
    private(set) var learned: [RecordID: Int64] = [:]

    /// The identifiers of the keys the ring dropped, by rotation, so a delivery played again can't bring one back,
    /// and a message sealed with one is known to be one the store can't open.
    private(set) var dropped: [RecordID: KeyID] = [:]

    /// The key of `rotation`, if the ring holds it.
    func key(for rotation: RecordID) -> SecretKey? {
        keys[rotation]
    }

    /// The rotation whose held key has the identifier `keyID`, with the key, among `rotations`.
    func key(withID keyID: KeyID, among rotations: some Sequence<RecordID>) -> EpochKey? {
        for rotation in rotations {
            if let key = keys[rotation], KeyID(of: key) == keyID {
                return EpochKey(rotation: rotation, key: key)
            }
        }
        return nil
    }

    /// Whether the ring dropped the key with the identifier `keyID`.
    func hasDropped(_ keyID: KeyID) -> Bool {
        dropped.values.contains(keyID)
    }

    /// Holds `key` as the key of `rotation`.
    mutating func insert(_ key: SecretKey, for rotation: RecordID) {
        keys[rotation] = key
        dropped[rotation] = nil
    }

    /// Holds a key that came in a delivery until it's checked: up to ``maximumCandidatesPerRotation`` different keys
    /// for one rotation, and at most `maximumPendingCount` in all. A key for a rotation the ring holds or dropped, a
    /// key already waiting, and a key past either limit are ignored, so nothing waiting is pushed out.
    mutating func receive(_ key: SecretKey, for rotation: RecordID, maximumPendingCount: Int) {
        guard keys[rotation] == nil, dropped[rotation] == nil, pending.count < maximumPendingCount else { return }
        let candidates = pending.filter { $0.rotation == rotation }
        guard candidates.count < Self.maximumCandidatesPerRotation,
              !candidates.contains(where: { $0.key.rawRepresentation == key.rawRepresentation }) else { return }
        pending.append(EpochKey(rotation: rotation, key: key))
    }

    /// Replaces the keys waiting to be checked.
    mutating func replacePending(with keys: [EpochKey]) {
        pending = keys
    }

    /// Notes `milliseconds` as when the store learned of each of `records` it hadn't, and forgets the others.
    mutating func learn(_ records: some Sequence<RecordID>, at milliseconds: Int64) {
        var learned: [RecordID: Int64] = [:]
        for record in records {
            learned[record] = self.learned[record] ?? milliseconds
        }
        self.learned = learned
    }

    /// Keeps only the keys of `rotations`, and remembers the identifiers of the others.
    mutating func retain(_ rotations: Set<RecordID>) {
        for (rotation, key) in keys where !rotations.contains(rotation) {
            dropped[rotation] = KeyID(of: key)
            keys[rotation] = nil
        }
    }

    /// Drops the keys of `dropped`, remembering their identifiers, and notes the dates in `learned` this ring has
    /// none for: what settling another copy of this ring changed, merged into this one without taking anything else
    /// from it.
    mutating func merge(dropped: [RecordID: KeyID], learned: [RecordID: Int64]) {
        for (rotation, keyID) in dropped {
            keys[rotation] = nil
            self.dropped[rotation] = keyID
        }
        for (rotation, milliseconds) in learned where self.learned[rotation] == nil {
            self.learned[rotation] = milliseconds
        }
    }

    /// Whether two rings hold the same keys, waiting keys, dates and dropped identifiers.
    static func == (lhs: KeyRing, rhs: KeyRing) -> Bool {
        lhs.keys.mapValues(\.rawRepresentation) == rhs.keys.mapValues(\.rawRepresentation)
            && lhs.pending.map(\.rotation) == rhs.pending.map(\.rotation)
            && lhs.pending.map(\.key.rawRepresentation) == rhs.pending.map(\.key.rawRepresentation)
            && lhs.learned == rhs.learned
            && lhs.dropped == rhs.dropped
    }
}

/// Which epochs' keys a store keeps: the current epoch's, and those of the previous epochs a group's history allows.
struct KeyRetention: Sendable, Hashable {
    /// How many epochs before the current one keep their keys.
    let maximumPreviousEpochs: Int
    /// How long an epoch's key is kept once a newer epoch started, in milliseconds.
    let previousEpochLifetimeMilliseconds: Int64

    /// The rotations whose keys are kept now, at `milliseconds` since 1970.
    ///
    /// The current epoch's keys are kept. An earlier epoch's are kept while it's at most ``maximumPreviousEpochs``
    /// before the current one and less than the lifetime has passed since this store learned of the first newer epoch,
    /// by its own clock, in `learned`; a rotation missing from `learned` is one it learns of now. The dates records
    /// carry are their authors' to choose, so they never decide when a key goes.
    func retainedRotations(in fold: Fold, learned: [RecordID: Int64], at milliseconds: Int64) -> Set<RecordID> {
        guard let current = fold.roster.currentRotation else { return [] }
        let previousCount = UInt64(max(0, maximumPreviousEpochs))
        let oldestEpoch = current.epoch > previousCount ? current.epoch - previousCount : 0
        let rotationsByEpoch = Dictionary(grouping: fold.rotations.values, by: \.epoch)
        var retained = Set<RecordID>()
        // When the store learned of the first newer epoch, for the epochs seen so far, newest first.
        var replacedAt = Int64.max
        for epoch in rotationsByEpoch.keys.sorted(by: >) {
            guard let rotations = rotationsByEpoch[epoch] else { continue }
            let isCurrent = epoch >= current.epoch || replacedAt == .max
            if epoch >= oldestEpoch, isCurrent || !hasExpired(replacedAt: replacedAt, at: milliseconds) {
                retained.formUnion(rotations.map(\.id))
            }
            replacedAt = min(replacedAt, rotations.map { learned[$0.id] ?? milliseconds }.min() ?? .max)
        }
        return retained
    }

    /// Whether the lifetime has passed between `replacedAt` and `milliseconds`, both in milliseconds since 1970.
    private func hasExpired(replacedAt: Int64, at milliseconds: Int64) -> Bool {
        let (elapsed, overflowed) = milliseconds.subtractingReportingOverflow(replacedAt)
        // Only dates far apart overflow: then the sign of the true difference decides.
        guard !overflowed else { return replacedAt < milliseconds }
        return elapsed >= previousEpochLifetimeMilliseconds
    }
}
