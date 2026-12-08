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

/// A key and the rotation that started its epoch.
struct EpochKey: Sendable {
    /// The rotation record.
    let rotation: RecordID
    /// The epoch's key.
    let key: SecretKey
}

/// The keys of a group's epochs a store holds, by the rotation that started each, and keys that came before their
/// rotation did.
///
/// The ring only stores: ``HeldGroup/settleKeys(for:retention:at:)`` decides which keys it takes and keeps.
struct KeyRing: Sendable {
    /// The keys of rotations in effect.
    private(set) var keys: [RecordID: SecretKey] = [:]

    /// Keys that came in deliveries and aren't checked yet, oldest first.
    private(set) var pending: [EpochKey] = []

    /// The key of `rotation`, if the ring holds it.
    func key(for rotation: RecordID) -> SecretKey? {
        keys[rotation]
    }

    /// Holds `key` as the key of `rotation`.
    mutating func insert(_ key: SecretKey, for rotation: RecordID) {
        keys[rotation] = key
    }

    /// Holds a key that came in a delivery until it's checked, keeping at most `maximumPendingCount` such keys.
    mutating func receive(_ key: SecretKey, for rotation: RecordID, maximumPendingCount: Int) {
        guard keys[rotation] == nil, !pending.contains(where: { $0.rotation == rotation }) else { return }
        pending.append(EpochKey(rotation: rotation, key: key))
        if pending.count > maximumPendingCount {
            pending.removeFirst(pending.count - max(0, maximumPendingCount))
        }
    }

    /// Replaces the keys waiting to be checked.
    mutating func replacePending(with keys: [EpochKey]) {
        pending = keys
    }

    /// Keeps only the keys of `rotations`.
    mutating func retain(_ rotations: Set<RecordID>) {
        keys = keys.filter { rotations.contains($0.key) }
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
    /// before the current one and less than the lifetime has passed since the first newer epoch began, by the clock
    /// of the member who began it. Dates come from signed records, so a delivery played again can't bring an old key
    /// back.
    func retainedRotations(in fold: Fold, at milliseconds: Int64) -> Set<RecordID> {
        guard let current = fold.roster.currentRotation else { return [] }
        let previousCount = UInt64(max(0, maximumPreviousEpochs))
        let oldestEpoch = current.epoch > previousCount ? current.epoch - previousCount : 0
        let rotationsByEpoch = Dictionary(grouping: fold.rotations.values, by: \.epoch)
        var retained = Set<RecordID>()
        // The date the first newer epoch began, for the epochs seen so far, newest first.
        var replacedAt = Int64.max
        for epoch in rotationsByEpoch.keys.sorted(by: >) {
            guard let rotations = rotationsByEpoch[epoch] else { continue }
            let isCurrent = epoch >= current.epoch || replacedAt == .max
            if epoch >= oldestEpoch, isCurrent || !hasExpired(replacedAt: replacedAt, at: milliseconds) {
                retained.formUnion(rotations.map(\.id))
            }
            replacedAt = min(replacedAt, rotations.map(\.milliseconds).min() ?? .max)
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
