import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

struct KeyRetentionTests {
    let creator = Identity()

    /// A group with rotations at epochs 1 to `count`, the epoch `n` one made at `n + 1` seconds.
    func rotations(_ count: Int) throws -> (fold: Fold, rotations: [Record]) {
        let creation = try Records.creation(by: creator)
        var records = [creation]
        for epoch in 1 ... count {
            records.append(try Records.rotation(
                by: creator,
                after: [records[records.count - 1]],
                epoch: UInt64(epoch),
                at: Int64(epoch + 1) * 1_000
            ))
        }
        return (try fold(of: records), Array(records.dropFirst()))
    }

    @Test("The current epoch's key and a given number of earlier ones are kept")
    func keepsRecentEpochs() throws {
        let (fold, rotations) = try rotations(5)
        let retention = KeyRetention(maximumPreviousEpochs: 2, previousEpochLifetimeMilliseconds: .max)

        #expect(retention.retainedRotations(in: fold, at: 10_000) == Set(rotations.suffix(3).map(\.id)))
        let none = KeyRetention(maximumPreviousEpochs: 0, previousEpochLifetimeMilliseconds: .max)
        #expect(none.retainedRotations(in: fold, at: 10_000) == [rotations[4].id])
        let all = KeyRetention(maximumPreviousEpochs: 10, previousEpochLifetimeMilliseconds: .max)
        #expect(all.retainedRotations(in: fold, at: 10_000) == Set(rotations.map(\.id)))
    }

    @Test("Lifetimes run from when the store learned of the next epoch, not from the dates records carry")
    func earlierKeysExpireByLearningDates() throws {
        let (fold, rotations) = try rotations(2)
        let retention = KeyRetention(maximumPreviousEpochs: 5, previousEpochLifetimeMilliseconds: 10_000)
        // Epoch 2's record says 3 seconds; the store learned of it at 50 seconds.
        let learned = [rotations[0].id: 50_000, rotations[1].id: 50_000] as [RecordID: Int64]

        #expect(retention.retainedRotations(in: fold, learned: learned, at: 59_999) == Set(rotations.map(\.id)))
        #expect(retention.retainedRotations(in: fold, learned: learned, at: 60_000) == [rotations[1].id])
        // A rotation the store hasn't noted counts as learned now.
        #expect(retention.retainedRotations(in: fold, learned: [:], at: 1_000_000) == Set(rotations.map(\.id)))
    }

    @Test("An earlier epoch's key goes a lifetime after the next epoch began; the current one stays")
    func earlierKeysExpire() throws {
        let (fold, rotations) = try rotations(3)
        let retention = KeyRetention(maximumPreviousEpochs: 5, previousEpochLifetimeMilliseconds: 10_000)

        // Epoch 2 was replaced at 4 seconds, epoch 1 at 3 seconds.
        #expect(retention.retainedRotations(in: fold, at: 12_999) == Set(rotations.map(\.id)))
        #expect(retention.retainedRotations(in: fold, at: 13_000) == [rotations[1].id, rotations[2].id])
        #expect(retention.retainedRotations(in: fold, at: 14_000) == [rotations[2].id])
        #expect(retention.retainedRotations(in: fold, at: 1_000_000_000) == [rotations[2].id])
    }

    @Test("Rotations made at once at the current epoch are all kept")
    func keepsConcurrentRotations() throws {
        let admin = newMember(.admin)
        let creation = try Records.creation(by: creator, others: [admin.member])
        let first = try Records.rotation(by: creator, after: [creation], epoch: 1, at: 2_000)
        let second = try Records.rotation(by: admin.identity, after: [creation], epoch: 1, at: 2_000)
        let result = try fold(of: [creation, first, second])
        let retention = KeyRetention(maximumPreviousEpochs: 0, previousEpochLifetimeMilliseconds: 0)

        #expect(retention.retainedRotations(in: result, at: 99_000) == [first.id, second.id])
    }

    @Test("Dates far apart don't overflow")
    func survivesExtremeDates() throws {
        let creation = try Records.creation(by: creator)
        let old = try Records.rotation(by: creator, after: [creation], epoch: 1, at: .min)
        let new = try Records.rotation(by: creator, after: [old], epoch: 2, at: .min)
        let result = try fold(of: [creation, old, new])
        let retention = KeyRetention(maximumPreviousEpochs: 1, previousEpochLifetimeMilliseconds: 1_000)

        #expect(retention.retainedRotations(in: result, at: .max) == [new.id])
        #expect(retention.retainedRotations(in: result, at: .min) == [old.id, new.id])
    }

    @Test("A group without a rotation keeps no keys")
    func keepsNothingWithoutRotations() throws {
        let result = try fold(of: [try Records.creation(by: creator)])

        #expect(KeyRetention(maximumPreviousEpochs: 3, previousEpochLifetimeMilliseconds: 1).retainedRotations(
            in: result,
            learned: [:],
            at: 0
        ).isEmpty)
    }

    @Test("A lifetime turns into whole milliseconds, saturating")
    func convertsLifetimes() {
        #expect(GroupStore.Limits.milliseconds(in: .seconds(7)) == 7_000)
        #expect(GroupStore.Limits.milliseconds(in: .milliseconds(1_500)) == 1_500)
        #expect(GroupStore.Limits.milliseconds(in: .microseconds(999)) == 0)
        #expect(GroupStore.Limits.milliseconds(in: .seconds(Int64.max)) == .max)
        #expect(GroupStore.Limits().keyRetention.previousEpochLifetimeMilliseconds == 7 * 24 * 60 * 60 * 1_000)
    }
}

extension KeyRetention {
    /// The rotations kept at `milliseconds` by a store that learned of each rotation as it was made: at its record's
    /// date.
    func retainedRotations(in fold: Fold, at milliseconds: Int64) -> Set<RecordID> {
        retainedRotations(in: fold, learned: fold.rotations.mapValues(\.milliseconds), at: milliseconds)
    }
}
