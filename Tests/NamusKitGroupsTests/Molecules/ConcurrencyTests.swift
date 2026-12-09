import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

/// Changes made at the same time, and changes dated back: every device reaches the same group, and nobody undoes their
/// removal.
struct ConcurrencyTests {
    let creator = Identity()
    let senior = newMember()
    let junior = newMember()
    let member = newMember()
    let mallory = newMember()

    /// The creation and two promotions: `senior` becomes an admin before `junior`.
    func openingRecords() throws -> [Record] {
        let creation = try Records.creation(by: creator, others: [senior.member, junior.member, member.member])
        let promoteSenior = try Records.make(.promote(senior.member.id), by: creator, after: [creation], at: 2_000)
        let promoteJunior = try Records.make(.promote(junior.member.id), by: creator, after: [promoteSenior], at: 3_000)
        return [creation, promoteSenior, promoteJunior]
    }

    @Test("A removed admin's records made beside their removal are cancelled, whatever date they claim")
    func removalCancelsBackDatedRecords() throws {
        let start = try openingRecords()
        let removal = try Records.make(.remove(junior.member.id), by: senior.identity, after: [start[2]], at: 10_000)
        let backDatedAddition = try Records.make(
            .add(mallory.member.identity, .admin), by: junior.identity, after: [start[2]], at: 9_000
        )
        let backDatedRotation = try Records.rotation(by: junior.identity, after: [start[2]], epoch: 1, at: 9_500)
        let records = start + [removal, backDatedAddition, backDatedRotation]
        let graph = try history(of: records)
        let result = Fold(graph)

        // Dated before the removal, they come before it in the order, so the fold starts again without them.
        #expect(graph.order.firstIndex(of: backDatedAddition.id)! < graph.order.firstIndex(of: removal.id)!)
        #expect(result.appliedIDs.contains(removal.id))
        #expect(!result.appliedIDs.contains(backDatedAddition.id))
        #expect(!result.appliedIDs.contains(backDatedRotation.id))
        #expect(result.roster.memberIDs == [creator.fingerprint, senior.member.id, member.member.id])
        #expect(result.rotations.isEmpty)
    }

    @Test("A leave stays in effect when the removal that cancelled it is cancelled in turn")
    func leaveSurvivesCascadingCancellations() throws {
        let start = try openingRecords()
        let juniorRemovesMember = try Records.make(
            .remove(member.member.id), by: junior.identity, after: [start[2]], at: 10_000
        )
        let memberLeaves = try Records.make(.leave, by: member.identity, after: [start[2]], at: 11_000)
        let seniorRemovesJunior = try Records.make(
            .remove(junior.member.id), by: senior.identity, after: [start[2]], at: 12_000
        )
        let result = try fold(of: start + [juniorRemovesMember, memberLeaves, seniorRemovesJunior])

        #expect(!result.appliedIDs.contains(juniorRemovesMember.id))
        #expect(result.appliedIDs.isSuperset(of: [memberLeaves.id, seniorRemovesJunior.id]))
        #expect(result.roster.memberIDs == [creator.fingerprint, senior.member.id])
    }

    @Test("A removed member's records that the removal followed stay in effect")
    func removalKeepsWhatItFollowed() throws {
        let start = try openingRecords()
        let addition = try Records.make(
            .add(mallory.member.identity, .member),
            by: junior.identity,
            after: [start[2]],
            at: 4_000
        )
        let removal = try Records.make(.remove(junior.member.id), by: senior.identity, after: [addition], at: 5_000)
        let result = try fold(of: start + [addition, removal])

        #expect(result.appliedIDs.isSuperset(of: [addition.id, removal.id]))
        #expect(result.roster.memberIDs.contains(mallory.member.id))
        #expect(!result.roster.memberIDs.contains(junior.member.id))
    }

    @Test("A junior admin can't take out a senior one, even dating it first: the senior's removal stands")
    func juniorNeverRemovesSenior() throws {
        let start = try openingRecords()
        let seniorRemovesJunior = try Records.make(
            .remove(junior.member.id), by: senior.identity, after: [start[2]], at: 10_000
        )
        let juniorRemovesSenior = try Records.make(
            .remove(senior.member.id), by: junior.identity, after: [start[2]], at: 3_500
        )
        let result = try fold(of: start + [juniorRemovesSenior, seniorRemovesJunior])

        #expect(result.roster.memberIDs.contains(senior.member.id))
        #expect(!result.roster.memberIDs.contains(junior.member.id))
        #expect(!result.appliedIDs.contains(juniorRemovesSenior.id))
    }

    @Test("A demotion cancels its target's concurrent records that take an admin, and keeps the others")
    func demotionCancelsAdminRecords() throws {
        let start = try openingRecords()
        let demotion = try Records.make(.demote(junior.member.id), by: senior.identity, after: [start[2]], at: 10_000)
        let addition = try Records.make(
            .add(mallory.member.identity, .member),
            by: junior.identity,
            after: [start[2]],
            at: 9_000
        )
        let rotation = try Records.rotation(by: junior.identity, after: [start[2]], epoch: 1, at: 9_500)
        let result = try fold(of: start + [demotion, addition, rotation])

        #expect(!result.appliedIDs.contains(addition.id))
        #expect(result.appliedIDs.contains(rotation.id))
        #expect(result.roster.seats[junior.member.id]?.role == .member)
        #expect(!result.roster.memberIDs.contains(mallory.member.id))
    }

    @Test("A leave cancels the leaver's own records made beside it")
    func leaveCancelsTheLeaversConcurrentRecords() throws {
        let start = try openingRecords()
        let leave = try Records.make(.leave, by: junior.identity, after: [start[2]], at: 10_000)
        let rename = try Records.make(.rename("Mine now"), by: junior.identity, after: [start[2]], at: 9_000)
        let result = try fold(of: start + [leave, rename])

        #expect(result.appliedIDs.contains(leave.id))
        #expect(!result.appliedIDs.contains(rename.id))
        #expect(result.roster.name == "Climbing")
    }

    @Test("Two admins adding people at once both count")
    func concurrentAdditionsBothApply() throws {
        let start = try openingRecords()
        let other = newMember()
        let bySenior = try Records.make(
            .add(mallory.member.identity, .member),
            by: senior.identity,
            after: [start[2]],
            at: 4_000
        )
        let byJunior = try Records.make(
            .add(other.member.identity, .member),
            by: junior.identity,
            after: [start[2]],
            at: 4_000
        )
        let result = try fold(of: start + [bySenior, byJunior])

        #expect(result.roster.memberIDs.isSuperset(of: [mallory.member.id, other.member.id]))
    }

    @Test("A promotion and a removal of one member at once resolve the same way on every device")
    func conflictsResolveByOrder() throws {
        let start = try openingRecords()
        let promotion = try Records.make(.promote(member.member.id), by: senior.identity, after: [start[2]], at: 4_000)
        let removal = try Records.make(.remove(member.member.id), by: junior.identity, after: [start[2]], at: 5_000)
        let result = try fold(of: start + [removal, promotion])

        // The promotion comes first, by date. It makes the member an admin ranked below the junior, who still outranks
        // them, so the removal stands too.
        #expect(result.appliedIDs.isSuperset(of: [promotion.id, removal.id]))
        #expect(!result.roster.memberIDs.contains(member.member.id))
    }

    @Test("Every order of arrival gives every device the same group")
    func convergesWhateverTheOrderOfArrival() throws {
        let start = try openingRecords()
        let removal = try Records.make(.remove(junior.member.id), by: senior.identity, after: [start[2]], at: 10_000)
        let backDated = try Records.make(
            .add(mallory.member.identity, .admin),
            by: junior.identity,
            after: [start[2]],
            at: 9_000
        )
        let rename = try Records.make(.rename("Bouldering"), by: creator, after: [start[2]], at: 9_900)
        let rotation = try Records.rotation(by: member.identity, after: [removal, rename], epoch: 1, at: 11_000)
        let late = [removal, backDated, rename, rotation]
        let expected = try fold(of: start + late)

        for permutation in permutations(of: late) {
            let result = try fold(of: start + permutation)
            #expect(result.roster == expected.roster)
            #expect(result.applied == expected.applied)
        }
        #expect(expected.roster.name == "Bouldering")
        #expect(expected.roster.currentRotation?.id == rotation.id)
        #expect(!expected.roster.memberIDs.contains(mallory.member.id))
    }

    @Test("A rotation's recipients are the members in the records it follows, not those after")
    func recipientsAreTheMembersTheRotationSaw() throws {
        let start = try openingRecords()
        let rotation = try Records.rotation(by: senior.identity, after: [start[2]], epoch: 1, at: 4_000)
        let concurrentRemoval = try Records.make(.remove(member.member.id), by: creator, after: [start[2]], at: 4_500)
        var group = HeldGroup(history: try history(of: start + [rotation, concurrentRemoval]))

        let recipients = group.recipients(of: rotation.id)
        let needsRotation = group.needsKeyRotation()

        #expect(recipients == [creator.fingerprint, senior.member.id, junior.member.id, member.member.id])
        #expect(needsRotation)
    }
}
