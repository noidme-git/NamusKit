import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

/// What a store opens from someone taken out of a group, or who left: a message from before, arriving late, opens for
/// a short while after the store learns they're out; one made later, under a key they kept, doesn't.
@Suite(.timeLimit(.minutes(1)))
struct GroupStoreFormerMemberTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device
    let cat: Device

    init() {
        ada = Device(clock: clock)
        bob = Device(clock: clock)
        cat = Device(clock: clock)
    }

    /// A group Ada created with Bob and Cat, delivered to them.
    func climbingGroup() async throws -> GroupID {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity, cat.publicIdentity])
        try await deliver(report, to: [bob, cat])
        return report.state.id
    }

    /// The epoch and key `device`'s store seals with now.
    func currentKey(of device: Device, in id: GroupID) async throws -> (epoch: UInt64, key: SecretKey) {
        var group = try #require(try await device.store.held(id))
        let sealingKey = group.sealingKey()
        let sealing = try #require(sealingKey)
        return (sealing.rotation.epoch, sealing.key)
    }

    @Test("Someone taken out can't go on sending under the key they kept once the grace period is over")
    func refusesAFormerMemberPastTheGracePeriod() async throws {
        let id = try await climbingGroup()
        let (epoch, keptKey) = try await currentKey(of: cat, in: id)
        try await deliver(try await ada.store.apply(.remove(cat.id), to: id), to: [bob, cat])
        // Two hours on: longer than the grace period, well within the earlier epoch's key lifetime.
        clock.advance(by: 2 * 60 * 60)

        let message = try MessageFormat.seal(
            Data("still here".utf8),
            groupID: id,
            epoch: epoch,
            key: keptKey,
            signedBy: cat.identity
        )

        await #expect(throws: GroupsError.senderNotAMember) { try await bob.store.open(message) }
        await #expect(throws: GroupsError.senderNotAMember) { try await ada.store.open(message) }
    }

    @Test("Someone who left can't go on sending under the key they kept once the grace period is over")
    func refusesALeaverPastTheGracePeriod() async throws {
        let id = try await climbingGroup()
        let (epoch, keptKey) = try await currentKey(of: cat, in: id)
        try await deliverAll(try await cat.store.apply(.leave, to: id), to: [ada, bob])
        clock.advance(by: 2 * 60 * 60)

        let message = try MessageFormat.seal(
            Data("back".utf8), groupID: id, epoch: epoch, key: keptKey, signedBy: cat.identity
        )

        await #expect(throws: GroupsError.senderNotAMember) { try await bob.store.open(message) }
    }

    @Test("A message sent before its sender was taken out opens when it arrives soon after the removal")
    func opensALateMessageWithinTheGracePeriod() async throws {
        let id = try await climbingGroup()
        let late = try await cat.store.seal(Data("On my way".utf8), in: id)
        try await deliver(try await ada.store.apply(.remove(cat.id), to: id), to: [bob, cat])
        clock.advance(by: 60)

        let opened = try await bob.store.open(late)

        #expect(opened.content == Data("On my way".utf8))
        #expect(opened.sender == cat.publicIdentity)
    }

    @Test("The grace period runs from when this store learned of the removal, by its own clock")
    func countsTheGracePeriodFromWhenThisStoreLearned() async throws {
        let id = try await climbingGroup()
        let late = try await cat.store.seal(Data("On my way".utf8), in: id)
        let removal = try await ada.store.apply(.remove(cat.id), to: id)
        // Bob's device was away for a day: the removal and Cat's message reach it together.
        clock.advance(by: 24 * 60 * 60)

        try await deliver(removal, to: [bob])

        #expect(try await bob.store.open(late).content == Data("On my way".utf8))
        clock.advance(by: 2 * 60 * 60)
        await #expect(throws: GroupsError.senderNotAMember) { try await bob.store.open(late) }
    }

    // MARK: Asking before a message opens

    @Test("A member, and someone out of the group for less than the grace period, may send to it")
    func admitsMemberAndRecentFormerMember() async throws {
        let id = try await climbingGroup()
        try await deliver(try await ada.store.apply(.remove(cat.id), to: id), to: [bob, cat])
        clock.advance(by: 60)

        #expect(try await bob.store.admitsMessage(from: ada.id, in: id))
        #expect(try await bob.store.admitsMessage(from: cat.id, in: id))
    }

    @Test("Someone out of the group for longer than the grace period may no longer send to it")
    func refusesAfterGrace() async throws {
        let id = try await climbingGroup()
        try await deliver(try await ada.store.apply(.remove(cat.id), to: id), to: [bob, cat])
        clock.advance(by: 2 * 60 * 60)

        #expect(try await !bob.store.admitsMessage(from: cat.id, in: id))
        #expect(try await bob.store.admitsMessage(from: ada.id, in: id))
    }

    @Test("A member is admitted by the roster alone, so while the secret store is locked too")
    func admitsAMemberWithoutKeys() async throws {
        let id = try await climbingGroup()
        try await deliver(try await ada.store.apply(.remove(cat.id), to: id), to: [bob, cat])
        let locked = SwitchableSecretStore()
        locked.isAvailable = false
        let restarted = GroupStore(identity: bob.identity, files: bob.files, secrets: locked, now: clock.reading)

        #expect(try await restarted.admitsMessage(from: ada.id, in: id))
        #expect(try await !restarted.admitsMessage(from: Identity().fingerprint, in: id))
        // Someone out of the group needs the date this store learned it, which its keys keep.
        await #expect(throws: SwitchableSecretStore.Unavailable.self) {
            try await restarted.admitsMessage(from: cat.id, in: id)
        }
    }

    @Test("A group the store doesn't hold admits no one, and someone never in a group isn't admitted to it")
    func unknownGroupAdmitsNoOne() async throws {
        let id = try await climbingGroup()
        let stranger = Device(clock: clock)

        #expect(try await !stranger.store.admitsMessage(from: ada.id, in: id))
        #expect(try await !bob.store.admitsMessage(from: stranger.id, in: id))
    }
}
