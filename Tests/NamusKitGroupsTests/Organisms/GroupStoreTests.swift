import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

/// A group of four devices on one clock, as each member's app would use its store.
struct GroupStoreTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device
    let cat: Device
    let dan: Device

    init() {
        ada = Device(clock: clock)
        bob = Device(clock: clock)
        cat = Device(clock: clock)
        dan = Device(clock: clock)
    }

    /// A group Ada created with Bob and Cat, delivered to them.
    func climbingGroup() async throws -> GroupID {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity, cat.publicIdentity])
        try await deliver(report, to: [bob, cat])
        return report.state.id
    }

    @Test("Creating a group delivers its history and first key to every member, who all see the same group")
    func createsAGroup() async throws {
        let report = try await ada.store.create(
            named: " Climbing ",
            members: [bob.publicIdentity, cat.publicIdentity, bob.publicIdentity, ada.publicIdentity]
        )

        #expect(report.state.name == "Climbing")
        #expect(report.state.members.map(\.id) == [ada.id, bob.id, cat.id])
        #expect(report.state.members.map(\.role) == [.admin, .member, .member])
        #expect(report.state.creator == ada.id)
        #expect(report.state.creationDate == clock.now)
        #expect(report.state.epoch == 1)
        #expect(report.changes.map(\.kind) == [
            .create(name: "Climbing", members: report.state.members),
            .rotateKey
        ])
        #expect(Set(report.deliveries.map(\.recipient)) == [bob.publicIdentity, cat.publicIdentity])
        #expect(!report.isMissingChanges)

        let received = try await deliver(report, to: [bob, cat])
        for device in [bob, cat] {
            #expect(try await device.store.load(report.state.id) == report.state)
            let deviceReport = try #require(received[device.id])
            #expect(deviceReport.changes.map(\.kind) == report.changes.map(\.kind))
            #expect(deviceReport.deliveries.isEmpty)
        }
    }

    @Test("Members read each other's messages, and see who sent each")
    func exchangesMessages() async throws {
        let id = try await climbingGroup()

        let fromBob = try await bob.store.seal(Data("Saturday at ten?".utf8), in: id)
        let fromAda = try await ada.store.seal(Data("Yes".utf8), in: id)

        let opened = try await cat.store.open(fromBob)
        #expect(opened.content == Data("Saturday at ten?".utf8))
        #expect(opened.sender == bob.publicIdentity)
        #expect(opened.groupID == id)
        #expect(opened.epoch == 1)
        #expect(try await bob.store.open(fromAda).sender == ada.publicIdentity)
        #expect(try await bob.store.open(fromBob).sender == bob.publicIdentity)
    }

    @Test("Someone added gets the whole history and the new key, and can't read what was sent before")
    func addsAMember() async throws {
        let id = try await climbingGroup()
        let before = try await bob.store.seal(Data("before".utf8), in: id)

        let report = try await ada.store.apply(.add(dan.publicIdentity), to: id)
        #expect(report.changes.map(\.kind) == [.add(dan.publicIdentity, role: .member), .rotateKey])
        #expect(report.state.epoch == 2)
        let received = try await deliver(report, to: [bob, cat, dan])

        let danReport = try #require(received[dan.id])
        #expect(danReport.state == report.state)
        #expect(danReport.changes.first?.kind == .add(dan.publicIdentity, role: .member))
        #expect(danReport.changes.first?.author == ada.id)
        let after = try await bob.store.seal(Data("after".utf8), in: id)
        #expect(try await dan.store.open(after).content == Data("after".utf8))
        await #expect(throws: GroupsError.epochTooOld) { try await dan.store.open(before) }
        #expect(try await cat.store.open(before).content == Data("before".utf8))
    }

    @Test("Someone taken out learns it, and can't read or send what comes after")
    func removesAMember() async throws {
        let id = try await climbingGroup()

        let report = try await ada.store.apply(.remove(cat.id), to: id)
        #expect(report.changes.map(\.kind) == [.remove(cat.id), .rotateKey])
        let received = try await deliver(report, to: [bob, cat])

        let catReport = try #require(received[cat.id])
        #expect(catReport.state.member(cat.id) == nil)
        #expect(catReport.changes.first?.kind == .remove(cat.id))
        let secret = try await bob.store.seal(Data("after".utf8), in: id)
        await #expect(throws: GroupsError.notAMember) { try await cat.store.open(secret) }
        await #expect(throws: GroupsError.notAMember) { try await cat.store.seal(Data("hi".utf8), in: id) }
        #expect(try await ada.store.open(secret).content == Data("after".utf8))
    }

    @Test("When a member leaves, the admin who ranks first rotates the key; others wait for it to send")
    func rotatesAfterALeave() async throws {
        let id = try await climbingGroup()

        let report = try await bob.store.apply(.leave, to: id)
        #expect(report.changes.map(\.kind) == [.leave])
        #expect(report.state.member(bob.id) == nil)
        await #expect(throws: GroupsError.notAMember) { try await bob.store.seal(Data("hi".utf8), in: id) }

        let catReport = try await cat.receiveAccepting(try delivery(in: report, for: cat).data)
        #expect(catReport.deliveries.isEmpty)
        await #expect(throws: GroupsError.keyRotationNeeded) { try await cat.store.seal(Data("hi".utf8), in: id) }

        let adaReport = try await ada.receiveAccepting(try delivery(in: report, for: ada).data)
        #expect(adaReport.changes.map(\.kind) == [.leave, .rotateKey])
        #expect(adaReport.deliveries.map(\.recipient) == [cat.publicIdentity])
        try await deliver(adaReport, to: [cat])

        let message = try await cat.store.seal(Data("hi".utf8), in: id)
        #expect(try await ada.store.open(message).epoch == 2)
    }

    @Test("Any member may rotate the key, and members then send under the new epoch")
    func anyMemberRotates() async throws {
        let id = try await climbingGroup()

        let report = try await cat.store.apply(.rotateKey, to: id)
        #expect(report.changes.map(\.kind) == [.rotateKey])
        #expect(report.state.epoch == 2)
        try await deliver(report, to: [ada, bob])

        let message = try await bob.store.seal(Data("hi".utf8), in: id)
        #expect(try await ada.store.open(message).epoch == 2)
    }

    @Test("Promotions, demotions and new names reach every member, without a new key")
    func changesRolesAndName() async throws {
        let id = try await climbingGroup()

        let promoted = try await ada.store.apply(.promote(bob.id), to: id)
        #expect(promoted.state.epoch == 1)
        try await deliver(promoted, to: [bob, cat])
        #expect(try await cat.store.load(id)?.member(bob.id)?.role == .admin)

        let renamed = try await bob.store.apply(.rename("Bouldering"), to: id)
        try await deliver(renamed, to: [ada, cat])
        #expect(try await ada.store.load(id)?.name == "Bouldering")

        let demoted = try await ada.store.apply(.demote(bob.id), to: id)
        try await deliver(demoted, to: [bob, cat])
        let state = try #require(try await bob.store.load(id))
        #expect(state.member(bob.id)?.role == .member)
        #expect(!state.allows(.rename("Mine"), by: bob.id))
        #expect(state.allows(.rename("Ours"), by: ada.id))
    }

    @Test("A change the rules don't allow throws and changes nothing")
    func refusesChangesTheRulesDontAllow() async throws {
        let id = try await climbingGroup()
        let before = try await ada.store.load(id)
        let unknownID = try GroupID(rawRepresentation: Data(count: 32))

        await #expect(throws: GroupsError.groupNotFound) { try await ada.store.apply(.leave, to: unknownID) }
        await #expect(throws: GroupsError.notAllowed) { try await bob.store.apply(.add(dan.publicIdentity), to: id) }
        await #expect(throws: GroupsError.notAllowed) { try await bob.store.apply(.remove(cat.id), to: id) }
        await #expect(throws: GroupsError.notAllowed) { try await ada.store.apply(.remove(ada.id), to: id) }
        await #expect(throws: GroupsError.alreadyAMember) {
            try await ada.store.apply(.add(bob.publicIdentity), to: id)
        }
        await #expect(throws: GroupsError.memberNotFound) { try await ada.store.apply(.remove(dan.id), to: id) }
        await #expect(throws: GroupsError.roleUnchanged) { try await ada.store.apply(.demote(bob.id), to: id) }
        await #expect(throws: GroupsError.lastAdmin) { try await ada.store.apply(.demote(ada.id), to: id) }
        #expect(try await ada.store.load(id) == before)

        try await deliver(try await ada.store.apply(.leave, to: id), to: [bob, cat])
        await #expect(throws: GroupsError.notAMember) { try await ada.store.apply(.rotateKey, to: id) }
        await #expect(throws: GroupsError.notAMember) { try await ada.store.makeHistoryDelivery(of: id, to: bob.id) }
    }

    @Test("A group starts with at most its most members, and never with two sharing a signing key")
    func refusesBadStarts() async throws {
        let crowd = (0 ..< GroupState.maximumMemberCount).map { _ in Identity().publicIdentity }
        await #expect(throws: GroupsError.groupFull) { try await ada.store.create(named: "Crowd", members: crowd) }

        let twin = PublicIdentity(
            verifyingKey: bob.publicIdentity.verifyingKey,
            agreementKey: PrivateAgreementKey().publicKey
        )
        await #expect(throws: GroupsError.alreadyAMember) {
            try await ada.store.create(named: "Twins", members: [bob.publicIdentity, twin])
        }
        #expect(try await ada.store.groups().isEmpty)
    }

    @Test("A version that meets a critical change it doesn't know still lets you leave, and nothing else")
    func leavesDespiteACriticalChangeANewerVersionMade() async throws {
        let id = try await climbingGroup()
        try await deliver(try await ada.store.apply(.promote(bob.id), to: id), to: [bob, cat])
        // Ada's newer version adds a change of a critical kind this version, Bob's, doesn't know.
        let latest = try #require(try await ada.store.history(of: id)?.history.orderedRecords.last)
        let critical = try Records.make(.unknown(kind: 0x80), by: ada.identity, after: [latest], at: 5_000)
        let contents = DeliveryFormat.Contents(groupID: id, records: [critical.bytes], keys: [])
        for device in [bob, cat] {
            let delivery = try DeliveryFormat.seal(contents, from: ada.identity, to: device.publicIdentity)
            try await device.store.receive(delivery.data)
        }

        await #expect(throws: GroupsError.unsupportedVersion) { try await bob.store.apply(.rename("Ours"), to: id) }
        await #expect(throws: GroupsError.unsupportedVersion) { try await bob.store.apply(.rotateKey, to: id) }
        await #expect(throws: GroupsError.unsupportedVersion) { try await bob.store.apply(.remove(cat.id), to: id) }
        let left = try await bob.store.apply(.leave, to: id)

        #expect(left.state.member(bob.id) == nil)
        #expect(left.changes.map(\.kind) == [.leave])
        let received = try await deliver(left, to: [cat])
        #expect(try #require(received[cat.id]).state.member(bob.id) == nil)
    }
}
