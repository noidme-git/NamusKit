import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

struct GroupStoreStorageTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device

    init() {
        ada = Device(clock: clock)
        bob = Device(clock: clock)
    }

    @Test("Groups, their histories and their keys are there after a restart")
    func survivesRestart() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let id = report.state.id
        let message = try await ada.store.seal(Data("before".utf8), in: id)

        let restartedAda = ada.restarted()
        let restartedBob = bob.restarted()

        #expect(try await restartedAda.store.groups() == [report.state])
        #expect(try await restartedBob.store.load(id) == report.state)
        #expect(try await restartedBob.store.open(message).content == Data("before".utf8))
        let after = try await restartedBob.store.seal(Data("after".utf8), in: id)
        #expect(try await restartedAda.store.open(after).sender == bob.publicIdentity)
    }

    @Test("A group's history lives in a file under the namespace, and its keys in one secret")
    func keepsAFileAndASecret() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let name = report.state.id.hexEncodedString()

        #expect(try ada.files.contents(of: "groups") == [name])
        #expect(ada.secrets.load("groups.\(name)") != nil)
        #expect(try ada.files.load("groups/\(name)") != nil)
    }

    @Test("Records waiting for earlier ones are still waiting after a restart")
    func keepsWaitingRecords() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let first = try await ada.store.apply(.rename("Bouldering"), to: report.state.id)
        let second = try await ada.store.apply(.rename("Trad"), to: report.state.id)
        #expect(try await bob.store.receive(try delivery(in: second, for: bob).data).isMissingRecords)

        let restarted = bob.restarted()
        let filled = try await restarted.store.receive(try delivery(in: first, for: bob).data)

        #expect(!filled.isMissingRecords)
        #expect(filled.state.name == "Trad")
    }

    @Test("Forgetting a group removes its file and its keys, and tells nobody")
    func forgetsAGroup() async throws {
        let kept = try await ada.store.create(named: "Kept", members: [])
        let forgotten = try await ada.store.create(named: "Forgotten", members: [bob.publicIdentity])

        try await ada.store.remove(forgotten.state.id)

        #expect(try await ada.store.load(forgotten.state.id) == nil)
        #expect(try await ada.store.groups() == [kept.state])
        #expect(ada.secrets.load("groups.\(forgotten.state.id.hexEncodedString())") == nil)
        #expect(try await ada.restarted().store.groups() == [kept.state])
    }

    @Test("Removing everything empties the stores, and the app's data wipe runs it")
    func wipes() async throws {
        let first = try await ada.store.create(named: "One", members: [])
        _ = try await ada.store.create(named: "Two", members: [bob.publicIdentity])
        var registry = Registry()
        ada.store.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        #expect(steps.map(\.id) == ["groups:groups"])

        let wipe = DataWipe(steps: steps, journal: InMemoryKeyValueStore())
        let report = await wipe.run()

        #expect(report.isComplete)
        #expect(try await ada.store.groups().isEmpty)
        #expect(try ada.files.contents(of: "").isEmpty)
        #expect(ada.secrets.load("groups.\(first.state.id.hexEncodedString())") == nil)
        #expect(try await ada.restarted().store.groups().isEmpty)
    }

    @Test("Two stores with different namespaces share the same file and secret stores safely")
    func namespacesKeepStoresApart() async throws {
        let other = GroupStore(identity: ada.identity, files: ada.files, secrets: ada.secrets, namespace: "work")
        let personal = try await ada.store.create(named: "Book club", members: [])
        let work = try await other.create(named: "Team", members: [])

        #expect(try await ada.store.groups() == [personal.state])
        #expect(try await other.groups() == [work.state])
        try await other.removeAll()
        #expect(try await ada.store.groups() == [personal.state])
    }

    @Test("A damaged file is reported, never overwritten by reading it")
    func reportsDamagedFiles() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [])
        let path = "groups/\(report.state.id.hexEncodedString())"
        try ada.files.save(Data([1, 2, 3]), to: path)

        let restarted = ada.restarted()

        await #expect(throws: GroupsError.malformedStoredData) { try await restarted.store.load(report.state.id) }
        #expect(try ada.files.load(path) == Data([1, 2, 3]))
    }

    @Test("Updates start with the groups held, then follow every change")
    func streamsUpdates() async throws {
        let stream = try await ada.store.updates()
        var iterator = stream.makeAsyncIterator()
        let initial = await iterator.next()
        #expect(initial == [])

        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let afterCreating = await iterator.next()
        #expect(afterCreating == [report.state])

        let renamed = try await ada.store.apply(.rename("Bouldering"), to: report.state.id)
        let afterRenaming = await iterator.next()
        #expect(afterRenaming == [renamed.state])
    }
}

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
        let header = MessageFormat.header(groupID: id, epoch: epoch)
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

        _ = try await cat.store.receive(try delivery(in: bobsRotation, for: cat).data)
        #expect(try await cat.store.open(bobsMessage).sender == bob.publicIdentity)

        _ = try await cat.store.receive(try delivery(in: removal, for: cat).data)
        let state = try #require(try await cat.store.load(id))
        #expect(state.member(bob.id) == nil)
        await #expect(throws: GroupsError.authenticationFailed) { try await cat.store.open(bobsMessage) }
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

        // The next epoch began 2 milliseconds after the clock's start, so its lifetime ends 2 milliseconds after a
        // minute.
        clock.advance(by: 59)
        #expect(try await bob.store.open(first).epoch == 1)

        clock.advance(by: 2)
        await #expect(throws: GroupsError.epochTooOld) { try await bob.store.open(first) }
        let current = try await ada.store.seal(Data("epoch 2".utf8), in: id)
        #expect(try await bob.store.open(current).epoch == 2)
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

        _ = try await bob.store.receive(try DeliveryFormat.seal(contents, to: bob.publicIdentity).data)

        await #expect(throws: GroupsError.keyRotationNeeded) { try await bob.store.seal(Data("hi".utf8), in: id) }
        let message = try await ada.store.seal(Data("hi".utf8), in: id)
        await #expect(throws: GroupsError.unknownEpoch) { try await bob.store.open(message) }
    }
}
