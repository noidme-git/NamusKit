import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

/// The rules every member's device applies to each record, checked on records made by hand.
struct RulesTests {
    let creator = Identity()

    @Test("A creation seats its creator first, as an admin, and the others in the order it lists them")
    func creationSeatsMembers() throws {
        let ada = newMember()
        let grace = newMember(.admin)
        let creation = try Records.creation(by: creator, name: " Trip ", others: [ada.member, grace.member])
        let state = GroupState(id: creation.groupID, roster: try fold(of: [creation]).roster)

        #expect(state.name == "Trip")
        #expect(state.creator == creator.fingerprint)
        #expect(state.members.map(\.id) == [creator.fingerprint, ada.member.id, grace.member.id])
        #expect(state.members.map(\.role) == [.admin, .member, .admin])
        #expect(state.epoch == 0)
    }

    @Test("Only admins add, and an addition joins in the role it gives")
    func onlyAdminsAdd() throws {
        let member = newMember()
        let newcomer = newMember()
        let creation = try Records.creation(by: creator, others: [member.member])
        let byMember = try Records.make(
            .add(newcomer.member.identity, .member),
            by: member.identity,
            after: [creation],
            at: 2_000
        )
        let byAdmin = try Records.make(
            .add(newcomer.member.identity, .admin),
            by: creator,
            after: [byMember],
            at: 3_000
        )
        let result = try fold(of: [creation, byMember, byAdmin])

        #expect(!result.appliedIDs.contains(byMember.id))
        #expect(result.appliedIDs.contains(byAdmin.id))
        #expect(result.roster.seats[newcomer.member.id]?.role == .admin)
    }

    @Test("Someone in the group, or sharing a signing key with someone in it, isn't added again")
    func refusesDuplicateMembers() throws {
        let member = newMember()
        let twin = PublicIdentity(
            verifyingKey: member.member.identity.verifyingKey,
            agreementKey: PrivateAgreementKey().publicKey
        )
        let creation = try Records.creation(by: creator, others: [member.member])
        let again = try Records.make(.add(member.member.identity, .member), by: creator, after: [creation], at: 2_000)
        let sharingKey = try Records.make(.add(twin, .member), by: creator, after: [again], at: 3_000)
        let result = try fold(of: [creation, again, sharingKey])

        #expect(result.applied == [creation.id])
        #expect(throws: GroupsError.alreadyAMember) {
            try result.roster.check(.add(twin, .member), by: creator.fingerprint)
        }
    }

    @Test("An admin takes members out, but not themselves: they leave")
    func removesMembers() throws {
        let member = newMember()
        let creation = try Records.creation(by: creator, others: [member.member])
        let removeSelf = try Records.make(.remove(creator.fingerprint), by: creator, after: [creation], at: 2_000)
        let remove = try Records.make(.remove(member.member.id), by: creator, after: [removeSelf], at: 3_000)
        let result = try fold(of: [creation, removeSelf, remove])

        #expect(result.applied == [creation.id, remove.id])
        #expect(result.roster.memberIDs == [creator.fingerprint])
    }

    @Test("Admins rank by when they became admins: the creator can't be removed or demoted, a junior can be")
    func adminsRankBySeniority() throws {
        let senior = newMember()
        let junior = newMember()
        let creation = try Records.creation(by: creator, others: [senior.member, junior.member])
        let promoteSenior = try Records.make(.promote(senior.member.id), by: creator, after: [creation], at: 2_000)
        let promoteJunior = try Records.make(.promote(junior.member.id), by: creator, after: [promoteSenior], at: 3_000)
        let juniorRemovesSenior = try Records.make(
            .remove(senior.member.id), by: junior.identity, after: [promoteJunior], at: 4_000
        )
        let seniorRemovesCreator = try Records.make(
            .remove(creator.fingerprint), by: senior.identity, after: [juniorRemovesSenior], at: 5_000
        )
        let seniorDemotesCreator = try Records.make(
            .demote(creator.fingerprint), by: senior.identity, after: [seniorRemovesCreator], at: 6_000
        )
        let seniorDemotesJunior = try Records.make(
            .demote(junior.member.id), by: senior.identity, after: [seniorDemotesCreator], at: 7_000
        )
        let result = try fold(of: [
            creation, promoteSenior, promoteJunior, juniorRemovesSenior, seniorRemovesCreator, seniorDemotesCreator,
            seniorDemotesJunior
        ])

        #expect(result.applied == [creation.id, promoteSenior.id, promoteJunior.id, seniorDemotesJunior.id])
        #expect(result.roster.seats[creator.fingerprint]?.role == .admin)
        #expect(result.roster.seats[senior.member.id]?.role == .admin)
        #expect(result.roster.seats[junior.member.id]?.role == .member)
        #expect(result.roster.seniorAdmin == creator.fingerprint)
    }

    @Test("An admin demotes themselves only while another admin remains")
    func selfDemotionNeedsAnotherAdmin() throws {
        let other = newMember()
        let creation = try Records.creation(by: creator, others: [other.member])
        let lonely = try fold(of: [creation])
        #expect(throws: GroupsError.lastAdmin) {
            try lonely.roster.check(.demote(creator.fingerprint), by: creator.fingerprint)
        }

        let promote = try Records.make(.promote(other.member.id), by: creator, after: [creation], at: 2_000)
        let stepDown = try Records.make(.demote(creator.fingerprint), by: creator, after: [promote], at: 3_000)
        let result = try fold(of: [creation, promote, stepDown])

        #expect(result.appliedIDs.contains(stepDown.id))
        #expect(result.roster.seats[creator.fingerprint]?.role == .member)
        #expect(result.roster.seniorAdmin == other.member.id)
    }

    @Test("Promoting an admin or demoting a member changes nothing")
    func roleMustChange() throws {
        let member = newMember()
        let creation = try Records.creation(by: creator, others: [member.member])
        let roster = try fold(of: [creation]).roster

        #expect(throws: GroupsError.roleUnchanged) {
            try roster.check(.promote(creator.fingerprint), by: creator.fingerprint)
        }
        #expect(throws: GroupsError.roleUnchanged) {
            try roster.check(.demote(member.member.id), by: creator.fingerprint)
        }
        #expect(throws: GroupsError.memberNotFound) {
            try roster.check(.promote(Identity().fingerprint), by: creator.fingerprint)
        }
    }

    @Test("When the last admin leaves, the member who joined first becomes one")
    func lastAdminLeaving() throws {
        let first = newMember()
        let second = newMember()
        let creation = try Records.creation(by: creator, others: [first.member, second.member])
        let leave = try Records.make(.leave, by: creator, after: [creation], at: 2_000)
        let result = try fold(of: [creation, leave])

        #expect(result.roster.memberIDs == [first.member.id, second.member.id])
        #expect(result.roster.seats[first.member.id]?.role == .admin)
        #expect(result.roster.seats[second.member.id]?.role == .member)
        #expect(result.roster.creator == creator.fingerprint)
    }

    @Test("A member who isn't in the group can't change it")
    func outsidersChangeNothing() throws {
        let outsider = newMember()
        let creation = try Records.creation(by: creator)
        let roster = try fold(of: [creation]).roster

        #expect(throws: GroupsError.notAMember) { try roster.check(.leave, by: outsider.member.id) }
        #expect(throws: GroupsError.notAMember) { try roster.check(.rename("X"), by: outsider.member.id) }
        #expect(throws: GroupsError.notAllowed) {
            try roster.check(.create(nonce: Data(), name: "", members: []), by: creator.fingerprint)
        }
    }

    @Test("Members rename nothing; admins rename, and the name is cleaned")
    func renames() throws {
        let member = newMember()
        let creation = try Records.creation(by: creator, others: [member.member])
        let byMember = try Records.make(.rename("Members"), by: member.identity, after: [creation], at: 2_000)
        let byAdmin = try Records.make(.rename("\u{202E}Admins \n only"), by: creator, after: [byMember], at: 3_000)
        let result = try fold(of: [creation, byMember, byAdmin])

        #expect(result.applied == [creation.id, byAdmin.id])
        #expect(result.roster.name == "Admins only")
    }

    @Test("A rotation applies only at the epoch its place gives, and any member may rotate")
    func rotationsNeedTheirEpoch() throws {
        let member = newMember()
        let creation = try Records.creation(by: creator, others: [member.member])
        let wrongEpoch = try Records.rotation(by: creator, after: [creation], epoch: 5, at: 2_000)
        let first = try Records.rotation(by: member.identity, after: [wrongEpoch], epoch: 2, at: 3_000)
        let result = try fold(of: [creation, wrongEpoch, first])

        // The wrong one still counts in the graph, so the next is epoch 2.
        #expect(result.applied == [creation.id, first.id])
        #expect(result.roster.currentRotation?.id == first.id)
        #expect(result.roster.currentRotation?.epoch == 2)
        #expect(Array(result.rotations.keys) == [first.id])
    }

    @Test("A kind a newer version makes changes nothing, but its author must be a member")
    func unknownKindsChangeNothing() throws {
        let creation = try Records.creation(by: creator)
        let unknown = try Records.make(.unknown(kind: 99), by: creator, after: [creation], at: 2_000)
        let result = try fold(of: [creation, unknown])
        let withoutIt = try fold(of: [creation])

        #expect(result.appliedIDs.contains(unknown.id))
        #expect(result.roster == withoutIt.roster)
    }

    @Test("A group is full at its most members")
    func limitsMembers() throws {
        let others = (1 ..< GroupState.maximumMemberCount).map { _ in Member(identity: Identity().publicIdentity) }
        let creation = try Records.creation(by: creator, others: others)
        let roster = try fold(of: [creation]).roster

        #expect(roster.memberIDs.count == GroupState.maximumMemberCount)
        #expect(throws: GroupsError.groupFull) {
            try roster.check(.add(Identity().publicIdentity, .member), by: creator.fingerprint)
        }
    }

    @Test("A state made for a preview ranks its admins in the order given, and follows the same rules")
    func makesPreviewStates() throws {
        let owner = newMember(.admin)
        let deputy = newMember(.admin)
        let guest = newMember()
        let id = try GroupID(rawRepresentation: Data(repeating: 5, count: 32))
        let state = GroupState(
            id: id,
            name: " Preview \n group ",
            members: [owner.member, deputy.member, guest.member],
            creator: owner.member.id,
            epoch: 4
        )

        #expect(state.name == "Preview group")
        #expect(state.members == [owner.member, deputy.member, guest.member])
        #expect(state.epoch == 4)
        #expect(state.creator == owner.member.id)
        #expect(state.allows(.remove(deputy.member.id), by: owner.member.id))
        #expect(!state.allows(.remove(owner.member.id), by: deputy.member.id))
        #expect(!state.allows(.add(Identity().publicIdentity), by: guest.member.id))
        #expect(state == GroupState(
            id: id,
            name: "Preview group",
            members: [owner.member, deputy.member, guest.member],
            creator: owner.member.id,
            epoch: 4
        ))
    }

    @Test("A state allows what its rules allow")
    func stateAllowsWhatRulesAllow() throws {
        let member = newMember()
        let creation = try Records.creation(by: creator, others: [member.member])
        let state = GroupState(id: creation.groupID, roster: try fold(of: [creation]).roster)
        let stranger = Identity().publicIdentity

        #expect(state.allows(.add(stranger), by: creator.fingerprint))
        #expect(!state.allows(.add(stranger), by: member.member.id))
        #expect(state.allows(.remove(member.member.id), by: creator.fingerprint))
        #expect(!state.allows(.remove(creator.fingerprint), by: member.member.id))
        #expect(state.allows(.leave, by: member.member.id))
        #expect(state.allows(.rotateKey, by: member.member.id))
        #expect(!state.allows(.rotateKey, by: stranger.fingerprint))
        #expect(state.member(member.member.id)?.role == .member)
        #expect(state.member(stranger.fingerprint) == nil)
    }
}

struct GroupStateTests {
    let creator = Identity()

    @Test("States are equal when everything they show is, whatever records lie behind them")
    func comparesWhatStatesShow() throws {
        let deputy = newMember()
        let creation = try Records.creation(by: creator, others: [deputy.member])
        let promotion = try Records.make(.promote(deputy.member.id), by: creator, after: [creation], at: 3_000)
        let noOp = try Records.make(.unknown(kind: 9), by: creator, after: [creation], at: 2_000)
        let laterPromotion = try Records.make(.promote(deputy.member.id), by: creator, after: [noOp], at: 3_000)
        let direct = GroupState(id: creation.groupID, roster: try fold(of: [creation, promotion]).roster)
        let throughNoOp = GroupState(
            id: creation.groupID,
            roster: try fold(of: [creation, noOp, laterPromotion]).roster
        )

        #expect(direct.roster != throughNoOp.roster)
        #expect(direct == throughNoOp)
        #expect(direct.hashValue == throughNoOp.hashValue)
        #expect(direct.admins.map(\.id) == [creator.fingerprint, deputy.member.id])
    }

    @Test("A role's Codable form is its name")
    func encodesRolesByName() throws {
        let admin = Member(identity: creator.publicIdentity, role: .admin)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(admin)) as? [String: Any]

        #expect(json?["role"] as? String == "admin")
        #expect(try JSONDecoder().decode(Member.self, from: JSONEncoder().encode(admin)) == admin)
    }
}
