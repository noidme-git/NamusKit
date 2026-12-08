import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
import Synchronization
import Testing

struct GroupStoreReceivingTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device
    let cat: Device

    init() {
        ada = Device(clock: clock)
        bob = Device(clock: clock)
        cat = Device(clock: clock)
    }

    @Test("Data that isn't a delivery for you is refused")
    func refusesOthersDeliveries() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let forBob = try delivery(in: report, for: bob)

        await #expect(throws: GroupsError.authenticationFailed) { try await cat.store.receive(forBob.data) }
        await #expect(throws: GroupsError.malformedData) { try await cat.store.receive(Data([1, 2, 3])) }
        #expect(try await cat.store.groups().isEmpty)
    }

    @Test("A change to a group the store doesn't hold, without the group's creation, is refused")
    func needsTheCreationOfANewGroup() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let rename = try await ada.store.apply(.rename("Bouldering"), to: report.state.id)

        await #expect(throws: GroupsError.groupNotFound) {
            try await bob.store.receive(try delivery(in: rename, for: bob).data)
        }
        #expect(try await bob.store.load(report.state.id) == nil)
    }

    @Test("A group's history that doesn't make you a member isn't kept")
    func refusesGroupsYouArentIn() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let records = try #require(try await ada.store.held(report.state.id)).history.orderedRecords.map(\.bytes)
        let contents = DeliveryFormat.Contents(groupID: report.state.id, records: records, keys: [])
        let toStranger = try DeliveryFormat.seal(contents, to: cat.publicIdentity)

        await #expect(throws: GroupsError.notAMember) { try await cat.store.receive(toStranger.data) }
        #expect(try await cat.store.groups().isEmpty)
    }

    @Test("The store asks the app before keeping a group someone added you to, naming who did")
    func asksBeforeJoining() async throws {
        let inviters = InviterLog()
        let adaID = ada.id
        let picky = Device(clock: clock) { inviter in
            inviters.record(inviter)
            return inviter.fingerprint != adaID
        }
        let welcoming = Device(clock: clock)
        let report = try await ada.store.create(
            named: "Climbing",
            members: [picky.publicIdentity, welcoming.publicIdentity]
        )

        await #expect(throws: GroupsError.invitationDeclined) {
            try await picky.store.receive(try delivery(in: report, for: picky).data)
        }
        #expect(inviters.all == [ada.publicIdentity])
        #expect(try await picky.store.load(report.state.id) == nil)
        #expect(try await welcoming.store.receive(try delivery(in: report, for: welcoming).data).state == report.state)
    }

    @Test("A delivery that arrives again changes nothing the second time")
    func ignoresCopies() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let data = try delivery(in: report, for: bob).data

        let first = try await bob.store.receive(data)
        let second = try await bob.store.receive(data)

        #expect(!first.changes.isEmpty)
        #expect(second.changes.isEmpty)
        #expect(second.deliveries.isEmpty)
        #expect(second.state == first.state)
    }

    @Test("A change that arrives before the one it follows waits for it")
    func waitsForEarlierChanges() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let first = try await ada.store.apply(.rename("Bouldering"), to: report.state.id)
        let second = try await ada.store.apply(.rename("Trad"), to: report.state.id)

        let early = try await bob.store.receive(try delivery(in: second, for: bob).data)
        #expect(early.isMissingRecords)
        #expect(early.changes.isEmpty)
        #expect(early.state.name == "Climbing")

        let late = try await bob.store.receive(try delivery(in: first, for: bob).data)
        #expect(!late.isMissingRecords)
        #expect(late.changes.map(\.kind) == [.rename("Bouldering"), .rename("Trad")])
        #expect(late.state.name == "Trad")
    }

    @Test("A member's delivery of the whole history fills in what a store missed, keys included")
    func resyncsFromAMember() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let added = try await ada.store.apply(.add(cat.publicIdentity), to: id)
        try await deliver(added, to: [cat])
        let renamed = try await ada.store.apply(.rename("Bouldering"), to: id)
        let message = try await cat.store.seal(Data("hi".utf8), in: id)

        let missing = try await bob.store.receive(try delivery(in: renamed, for: bob).data)
        #expect(missing.isMissingRecords)
        await #expect(throws: GroupsError.unknownEpoch) { try await bob.store.open(message) }

        let full = try await ada.store.delivery(of: id, to: bob.id)
        #expect(full.recipient == bob.publicIdentity)
        let filled = try await bob.store.receive(full.data)
        let adaState = try await ada.store.load(id)
        #expect(!filled.isMissingRecords)
        #expect(filled.state == adaState)
        #expect(filled.changes.map(\.kind) == [
            .add(cat.publicIdentity, role: .member), .rotateKey, .rename("Bouldering")
        ])
        #expect(try await bob.store.open(message).sender == cat.publicIdentity)
        await #expect(throws: GroupsError.memberNotFound) {
            try await ada.store.delivery(of: id, to: Identity().fingerprint)
        }
    }

    @Test("A message from an epoch whose start hasn't arrived waits; it opens once it has")
    func waitsForANewEpoch() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let rotation = try await ada.store.apply(.rotateKey, to: report.state.id)
        let message = try await ada.store.seal(Data("new key".utf8), in: report.state.id)

        await #expect(throws: GroupsError.unknownEpoch) { try await bob.store.open(message) }
        try await deliver(rotation, to: [bob])
        #expect(try await bob.store.open(message).content == Data("new key".utf8))
    }

    @Test("Messages of a group the store doesn't hold, or that don't parse, are refused")
    func refusesUnknownMessages() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let message = try await ada.store.seal(Data("hi".utf8), in: report.state.id)

        await #expect(throws: GroupsError.groupNotFound) { try await cat.store.open(message) }
        await #expect(throws: GroupsError.malformedData) { try await bob.store.open(Data([1, 2, 3])) }
        var changed = message
        changed[changed.count - 1] ^= 0x01
        try await deliver(report, to: [bob])
        await #expect(throws: GroupsError.authenticationFailed) { try await bob.store.open(changed) }
    }

    @Test("Two admins changing the group at once end with one key held by exactly the members")
    func repairsTheKeyAfterConcurrentChanges() async throws {
        let dan = Device(clock: clock)
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        try await deliver(try await ada.store.apply(.promote(bob.id), to: id), to: [bob])

        // Each adds someone without having seen the other's addition.
        let byAda = try await ada.store.apply(.add(cat.publicIdentity), to: id)
        let byBob = try await bob.store.apply(.add(dan.publicIdentity), to: id)
        try await deliver(byAda, to: [cat])
        try await deliver(byBob, to: [dan])
        let adaHearsBob = try await ada.store.receive(try delivery(in: byBob, for: ada).data)
        #expect(adaHearsBob.changes.last?.kind == .rotateKey)
        try await deliverAll(adaHearsBob, to: [bob, cat, dan])
        for device in [cat, dan] {
            _ = try await device.store.receive(try await ada.store.delivery(of: id, to: device.id).data)
        }
        _ = try await bob.store.receive(try delivery(in: byAda, for: bob).data)

        let state = try #require(try await ada.store.load(id))
        #expect(Set(state.members.map(\.id)) == [ada.id, bob.id, cat.id, dan.id])
        let message = try await dan.store.seal(Data("all here".utf8), in: id)
        for device in [ada, bob, cat] {
            #expect(try await device.store.load(id) == state)
            #expect(try await device.store.open(message).sender == dan.publicIdentity)
        }
    }
}

/// The inviters a store's `acceptsInvitation` was asked about.
final class InviterLog: Sendable {
    private let inviters = Mutex<[PublicIdentity]>([])

    /// Notes that the store asked about `inviter`.
    func record(_ inviter: PublicIdentity) {
        inviters.withLock { $0.append(inviter) }
    }

    /// Every inviter asked about, in order.
    var all: [PublicIdentity] {
        inviters.withLock { $0 }
    }
}
