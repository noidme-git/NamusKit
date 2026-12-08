import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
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

        await #expect(throws: GroupsError.authenticationFailed) { try await cat.receiveAccepting(forBob.data) }
        await #expect(throws: GroupsError.malformedData) { try await cat.receiveAccepting(Data([1, 2, 3])) }
        #expect(try await cat.store.groups().isEmpty)
    }

    @Test("A change to a group the store doesn't hold, without the group's creation, is refused")
    func needsTheCreationOfANewGroup() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let rename = try await ada.store.apply(.rename("Bouldering"), to: report.state.id)

        await #expect(throws: GroupsError.groupNotFound) {
            try await bob.receiveAccepting(try delivery(in: rename, for: bob).data)
        }
        #expect(try await bob.store.load(report.state.id) == nil)
    }

    @Test("A group's history that doesn't make you a member isn't kept")
    func refusesGroupsYouArentIn() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let records = try #require(try await ada.store.held(report.state.id)).history.orderedRecords.map(\.bytes)
        let contents = DeliveryFormat.Contents(groupID: report.state.id, records: records, keys: [])
        let toStranger = try DeliveryFormat.seal(contents, from: ada.identity, to: cat.publicIdentity)

        await #expect(throws: GroupsError.notAMember) { try await cat.receiveAccepting(toStranger.data) }
        #expect(try await cat.store.groups().isEmpty)
    }

    @Test("A group someone added you to comes as an invitation, naming who did, and is kept only once accepted")
    func joinsOnlyOnAcceptance() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity, cat.publicIdentity])
        let id = report.state.id

        let invited = try await bob.store.receive(try delivery(in: report, for: bob).data)
        let invitation = try #require(invited.invitation)
        #expect(invitation.inviter == ada.publicIdentity)
        #expect(invitation.state == report.state)
        #expect(invited.deliveries.isEmpty)
        #expect(try await bob.store.load(id) == nil)
        #expect(try await bob.store.groups().isEmpty)

        let joined = try await bob.store.accept(invitation)
        #expect(joined.invitation == nil)
        #expect(joined.state == report.state)
        #expect(joined.changes.first?.kind == .create(name: "Climbing", members: report.state.members))
        #expect(try await bob.store.load(id) == report.state)
        let message = try await ada.store.seal(Data("hi".utf8), in: id)
        #expect(try await bob.store.open(message).content == Data("hi".utf8))
        #expect(try await bob.store.accept(invitation).changes.isEmpty)

        // Declining is dropping the invitation: nothing was kept.
        _ = try #require(try await cat.store.receive(try delivery(in: report, for: cat).data).invitation)
        #expect(try await cat.store.load(id) == nil)
        await #expect(throws: GroupsError.malformedData) {
            try await cat.store.accept(GroupStore.Invitation(state: report.state, inviter: ada.publicIdentity))
        }
    }

    @Test("Being added back to a group you left comes as an invitation too")
    func asksBeforeRejoining() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        try await deliverAll(try await bob.store.apply(.leave, to: id), to: [ada])
        let readded = try await ada.store.apply(.add(bob.publicIdentity), to: id)
        let message = try await ada.store.seal(Data("welcome back".utf8), in: id)

        let invited = try await bob.store.receive(try delivery(in: readded, for: bob).data)
        let invitation = try #require(invited.invitation)
        #expect(invitation.inviter == ada.publicIdentity)
        #expect(try await bob.store.load(id)?.member(bob.id) == nil)
        await #expect(throws: GroupsError.notAMember) { try await bob.store.open(message) }

        let rejoined = try await bob.store.accept(invitation)
        #expect(rejoined.state.member(bob.id) != nil)
        #expect(try await bob.store.open(message).content == Data("welcome back".utf8))
    }

    @Test("A delivery from someone outside the group leaves its history and keys as they were")
    func ignoresOutsiders() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let path = await bob.store.path(for: id)
        let secretKey = await bob.store.secretKey(for: id)
        let fileBefore = try bob.files.load(path)
        let keysBefore = bob.secrets.load(secretKey)
        let creation = try #require(try await ada.store.held(id)).history.orderedRecords[0]
        let junk = try (0 ..< 5).map { index in
            try Records.make(.rename("Junk \(index)"), by: cat.identity, after: [creation], at: 2_000)
        }
        let contents = DeliveryFormat.Contents(
            groupID: id,
            records: junk.map(\.bytes),
            keys: [EpochKey(rotation: creation.id, key: SecretKey())]
        )
        let fromCat = try DeliveryFormat.seal(contents, from: cat.identity, to: bob.publicIdentity)

        await #expect(throws: GroupsError.senderNotAMember) { try await bob.store.receive(fromCat.data) }
        #expect(try bob.files.load(path) == fileBefore)
        #expect(bob.secrets.load(secretKey) == keysBefore)
        #expect(try await bob.restarted().store.held(id)?.history.pending.isEmpty == true)
    }

    @Test("A history delivery to a member added later carries only the keys sealed to them")
    func resyncKeepsOlderKeysFromNewcomers() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let id = report.state.id
        let added = try await ada.store.apply(.add(cat.publicIdentity), to: id)
        try await deliver(added, to: [cat])

        let resync = try await ada.store.makeHistoryDelivery(of: id, to: cat.id)
        let opened = try DeliveryFormat.open(resync.data, with: cat.identity)
        let group = try #require(try await ada.store.held(id))
        let current = try #require(group.fold.roster.currentRotation)
        #expect(opened.sender == ada.publicIdentity)
        #expect(opened.contents.keys.map(\.rotation) == [current.id])
        #expect(current.epoch == 2)
    }

    @Test("A change already reported that a later removal cancels is reported as revoked")
    func reportsRevokedChanges() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity, cat.publicIdentity])
        try await deliver(report, to: [bob, cat])
        let id = report.state.id
        try await deliverAll(try await ada.store.apply(.promote(bob.id), to: id), to: [bob, cat])

        let rename = try await bob.store.apply(.rename("Bob's"), to: id)
        let removal = try await ada.store.apply(.remove(bob.id), to: id)
        let renamed = try await cat.store.receive(try delivery(in: rename, for: cat).data)
        #expect(renamed.changes.map(\.kind) == [.rename("Bob's")])

        let removed = try await cat.store.receive(try delivery(in: removal, for: cat).data)
        #expect(removed.revokedChanges.map(\.kind) == [.rename("Bob's")])
        #expect(removed.state.name == "Climbing")
        let kinds = try await cat.store.changes(in: id).map(\.kind)
        #expect(kinds.contains(.remove(bob.id)))
        #expect(!kinds.contains(.rename("Bob's")))
        let unknown = try GroupID(rawRepresentation: Data(count: 32))
        await #expect(throws: GroupsError.groupNotFound) { try await cat.store.changes(in: unknown) }
    }

    @Test("A delivery that arrives again changes nothing the second time")
    func ignoresCopies() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let data = try delivery(in: report, for: bob).data

        let first = try await bob.receiveAccepting(data)
        let second = try await bob.receiveAccepting(data)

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

        let early = try await bob.receiveAccepting(try delivery(in: second, for: bob).data)
        #expect(early.isMissingChanges)
        #expect(early.changes.isEmpty)
        #expect(early.state.name == "Climbing")

        let late = try await bob.receiveAccepting(try delivery(in: first, for: bob).data)
        #expect(!late.isMissingChanges)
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

        let missing = try await bob.receiveAccepting(try delivery(in: renamed, for: bob).data)
        #expect(missing.isMissingChanges)
        await #expect(throws: GroupsError.unknownEpoch) { try await bob.store.open(message) }

        let full = try await ada.store.makeHistoryDelivery(of: id, to: bob.id)
        #expect(full.recipient == bob.publicIdentity)
        let filled = try await bob.receiveAccepting(full.data)
        let adaState = try await ada.store.load(id)
        #expect(!filled.isMissingChanges)
        #expect(filled.state == adaState)
        #expect(filled.changes.map(\.kind) == [
            .add(cat.publicIdentity, role: .member), .rotateKey, .rename("Bouldering")
        ])
        #expect(try await bob.store.open(message).sender == cat.publicIdentity)
        await #expect(throws: GroupsError.memberNotFound) {
            try await ada.store.makeHistoryDelivery(of: id, to: Identity().fingerprint)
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
        let adaHearsBob = try await ada.receiveAccepting(try delivery(in: byBob, for: ada).data)
        #expect(adaHearsBob.changes.last?.kind == .rotateKey)
        try await deliverAll(adaHearsBob, to: [bob, cat, dan])
        for device in [cat, dan] {
            _ = try await device.receiveAccepting(try await ada.store.makeHistoryDelivery(of: id, to: device.id).data)
        }
        _ = try await bob.receiveAccepting(try delivery(in: byAda, for: bob).data)

        let state = try #require(try await ada.store.load(id))
        #expect(Set(state.members.map(\.id)) == [ada.id, bob.id, cat.id, dan.id])
        let message = try await dan.store.seal(Data("all here".utf8), in: id)
        for device in [ada, bob, cat] {
            #expect(try await device.store.load(id) == state)
            #expect(try await device.store.open(message).sender == dan.publicIdentity)
        }
    }
}
