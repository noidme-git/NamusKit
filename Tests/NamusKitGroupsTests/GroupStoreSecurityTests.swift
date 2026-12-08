import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

struct GroupStoreSecurityTests {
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

    @Test("A member can't pass a message off as another member's")
    func refusesImpersonation() async throws {
        let id = try await climbingGroup()
        let (epoch, key) = try await currentKey(of: bob, in: id)
        let content = Data("Meet at mine".utf8)
        let header = MessageFormat.header(groupID: id, epoch: epoch, keyID: KeyID(of: key))
        var signed = MessageFormat.signatureLabel
        signed.append(header.bytes)
        signed.append(content)
        let bobsSignature = try bob.identity.signingKey.signature(for: signed)
        let inner = ada.id.rawRepresentation + bobsSignature.rawRepresentation + content
        let sealed = try MessageFormat.messageKey(from: key).seal(inner, authenticating: header.bytes)
        let forged = header.bytes + sealed

        await #expect(throws: GroupsError.authenticationFailed) { try await cat.store.open(forged) }
    }

    @Test("Someone taken out can't send under a key they got from a member")
    func refusesSendersWithoutTheEpoch() async throws {
        let id = try await climbingGroup()
        try await deliver(try await ada.store.apply(.remove(cat.id), to: id), to: [bob, cat])
        let (epoch, leakedKey) = try await currentKey(of: bob, in: id)

        let message = try MessageFormat.seal(
            Data("still here".utf8),
            groupID: id,
            epoch: epoch,
            key: leakedKey,
            signedBy: cat.identity
        )

        await #expect(throws: GroupsError.authenticationFailed) { try await ada.store.open(message) }
    }

    @Test("A key rotation made by someone beside their removal is cancelled, and its key dropped")
    func dropsTheKeyOfACancelledRotation() async throws {
        let id = try await climbingGroup()
        let bobsRotation = try await bob.store.apply(.rotateKey, to: id)
        let bobsMessage = try await bob.store.seal(Data("my key".utf8), in: id)
        let removal = try await ada.store.apply(.remove(bob.id), to: id)

        _ = try await cat.receiveAccepting(try delivery(in: bobsRotation, for: cat).data)
        #expect(try await cat.store.open(bobsMessage).sender == bob.publicIdentity)

        _ = try await cat.receiveAccepting(try delivery(in: removal, for: cat).data)
        let state = try #require(try await cat.store.load(id))
        #expect(state.member(bob.id) == nil)
        await #expect(throws: GroupsError.epochTooOld) { try await cat.store.open(bobsMessage) }
        let fromAda = try await ada.store.seal(Data("new key".utf8), in: id)
        #expect(try await cat.store.open(fromAda).sender == ada.publicIdentity)
    }

    @Test("Messages of epochs older than the store keeps can't be opened")
    func dropsOldEpochs() async throws {
        let limits = GroupStore.Limits(maximumPreviousEpochs: 1)
        let ada = Device(clock: clock, limits: limits)
        let bob = Device(clock: clock, limits: limits)
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let first = try await ada.store.seal(Data("epoch 1".utf8), in: id)

        try await deliver(try await ada.store.apply(.rotateKey, to: id), to: [bob])
        #expect(try await bob.store.open(first).epoch == 1)

        try await deliver(try await ada.store.apply(.rotateKey, to: id), to: [bob])
        await #expect(throws: GroupsError.epochTooOld) { try await bob.store.open(first) }
    }

    @Test("An earlier epoch's key goes once its lifetime has passed since the next epoch began")
    func expiresOldEpochs() async throws {
        let limits = GroupStore.Limits(previousEpochLifetime: .seconds(60))
        let ada = Device(clock: clock, limits: limits)
        let bob = Device(clock: clock, limits: limits)
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let first = try await ada.store.seal(Data("epoch 1".utf8), in: id)
        try await deliver(try await ada.store.apply(.rotateKey, to: id), to: [bob])

        // Bob's store learned of the next epoch at the clock's start, so the first epoch's key goes a minute later.
        clock.advance(by: 59)
        #expect(try await bob.store.open(first).epoch == 1)

        clock.advance(by: 2)
        await #expect(throws: GroupsError.epochTooOld) { try await bob.store.open(first) }
        let current = try await ada.store.seal(Data("epoch 2".utf8), in: id)
        #expect(try await bob.store.open(current).epoch == 2)
    }

    @Test("An expired key goes from the secret store too, on the next read or when the app asks")
    func removesExpiredKeysFromStorage() async throws {
        let limits = GroupStore.Limits(previousEpochLifetime: .seconds(60))
        let ada = Device(clock: clock, limits: limits)
        let bob = Device(clock: clock, limits: limits)
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let firstRotation = try #require(try await ada.store.held(id)?.fold.roster.currentRotation)
        let message = try await ada.store.seal(Data("epoch 1".utf8), in: id)
        try await deliver(try await ada.store.apply(.rotateKey, to: id), to: [bob])
        let secretKey = await bob.store.secretKey(for: id)
        let storedRing = { [bob] in try StoredGroup.decodeKeyRing(try #require(bob.secrets.load(secretKey))) }
        #expect(try storedRing().key(for: firstRotation.id) != nil)

        clock.advance(by: 61)
        await #expect(throws: GroupsError.epochTooOld) { try await bob.store.open(message) }
        #expect(try storedRing().key(for: firstRotation.id) == nil)

        let adaSecretKey = await ada.store.secretKey(for: id)
        try await ada.restarted().store.removeExpiredKeys()
        let adaRing = try StoredGroup.decodeKeyRing(try #require(ada.secrets.load(adaSecretKey)))
        #expect(adaRing.key(for: firstRotation.id) == nil)
        #expect(adaRing.keys.count == 1)
    }

    @Test("A second store that only reads removes expired keys without undoing keys the first saved meanwhile")
    func readsNeverOverwriteNewerKeys() async throws {
        let limits = GroupStore.Limits(previousEpochLifetime: .seconds(60))
        let ada = Device(clock: clock, limits: limits)
        let bob = Device(clock: clock, limits: limits)
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let first = try await ada.store.seal(Data("epoch 1".utf8), in: id)
        try await deliver(try await ada.store.apply(.rotateKey, to: id), to: [bob])
        let reader = bob.restarted()
        #expect(try await reader.store.open(first).epoch == 1)

        try await deliver(try await ada.store.apply(.rotateKey, to: id), to: [bob])
        let third = try await ada.store.seal(Data("epoch 3".utf8), in: id)
        clock.advance(by: 61)
        await #expect(throws: GroupsError.epochTooOld) { try await reader.store.open(first) }

        #expect(try await bob.restarted().store.open(third).content == Data("epoch 3".utf8))
    }

    @Test("A store that doesn't remove expired keys when reading writes nothing on reads, yet never uses them")
    func readOnlyStoresWriteNothing() async throws {
        let limits = GroupStore.Limits(previousEpochLifetime: .seconds(60))
        let ada = Device(clock: clock, limits: limits)
        let bob = Device(clock: clock, limits: limits)
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let first = try await ada.store.seal(Data("epoch 1".utf8), in: id)
        try await deliver(try await ada.store.apply(.rotateKey, to: id), to: [bob])
        let secretKey = await bob.store.secretKey(for: id)
        let stored = try #require(bob.secrets.load(secretKey))
        let reader = GroupStore(
            identity: bob.identity,
            files: bob.files,
            secrets: bob.secrets,
            limits: limits,
            now: clock.reading,
            removesExpiredKeysWhenReading: false
        )

        clock.advance(by: 61)
        await #expect(throws: GroupsError.epochTooOld) { try await reader.open(first) }
        #expect(bob.secrets.load(secretKey) == stored)

        try await reader.removeExpiredKeys()
        #expect(try StoredGroup.decodeKeyRing(try #require(bob.secrets.load(secretKey))).keys.count == 1)
    }

    @Test("Two members rotating the key at once each open the other's messages, waiting for the other's key first")
    func opensConcurrentRotationsOfOneEpoch() async throws {
        let id = try await climbingGroup()
        let bobsRotation = try await bob.store.apply(.rotateKey, to: id)
        let catsRotation = try await cat.store.apply(.rotateKey, to: id)
        let fromBob = try await bob.store.seal(Data("from Bob".utf8), in: id)
        let fromCat = try await cat.store.seal(Data("from Cat".utf8), in: id)
        #expect(bobsRotation.state.epoch == catsRotation.state.epoch)

        await #expect(throws: GroupsError.unknownEpoch) { try await cat.store.open(fromBob) }
        await #expect(throws: GroupsError.unknownEpoch) { try await bob.store.open(fromCat) }
        try await deliver(catsRotation, to: [ada])
        await #expect(throws: GroupsError.unknownEpoch) { try await ada.store.open(fromBob) }
        #expect(try await ada.store.open(fromCat).sender == cat.publicIdentity)

        try await deliver(bobsRotation, to: [ada, cat])
        try await deliver(catsRotation, to: [bob])
        for device in [ada, bob, cat] {
            #expect(try await device.store.open(fromBob).content == Data("from Bob".utf8))
            #expect(try await device.store.open(fromCat).content == Data("from Cat".utf8))
        }
    }

    @Test("A record dated in the future doesn't date later changes, or keep old keys past their lifetime")
    func ignoresFutureDates() async throws {
        let limits = GroupStore.Limits(previousEpochLifetime: .seconds(60))
        let ada = Device(clock: clock, limits: limits)
        let fast = Device(clock: TestClock(clock.now.addingTimeInterval(10 * 365 * 24 * 60 * 60)), limits: limits)
        let report = try await ada.store.create(named: "Climbing", members: [fast.publicIdentity])
        try await deliver(report, to: [fast])
        let id = report.state.id
        let first = try await ada.store.seal(Data("epoch 1".utf8), in: id)

        let futureRotation = try await fast.store.apply(.rotateKey, to: id)
        #expect(try #require(futureRotation.changes.last).date > clock.now)
        try await deliver(futureRotation, to: [ada])
        clock.advance(by: 61)

        await #expect(throws: GroupsError.epochTooOld) { try await ada.store.open(first) }
        let rename = try await ada.store.apply(.rename("Bouldering"), to: id)
        #expect(try #require(rename.changes.last).date == clock.now)
    }

    @Test("A key that doesn't match its rotation's commitment is never used")
    func refusesKeysThatDontMatch() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let id = report.state.id
        let records = try #require(try await ada.store.held(id)).history.orderedRecords
        let rotation = try #require(records.last)
        let contents = DeliveryFormat.Contents(
            groupID: id,
            records: records.map(\.bytes),
            keys: [EpochKey(rotation: rotation.id, key: SecretKey())]
        )

        let fromAda = try DeliveryFormat.seal(contents, from: ada.identity, to: bob.publicIdentity)
        _ = try await bob.receiveAccepting(fromAda.data)

        await #expect(throws: GroupsError.keyRotationNeeded) { try await bob.store.seal(Data("hi".utf8), in: id) }
        let message = try await ada.store.seal(Data("hi".utf8), in: id)
        await #expect(throws: GroupsError.unknownEpoch) { try await bob.store.open(message) }
    }
}
