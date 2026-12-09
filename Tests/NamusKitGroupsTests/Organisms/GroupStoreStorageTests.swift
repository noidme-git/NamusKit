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

        #expect(try ada.files.contentsOfDirectory(at: "groups") == [name])
        #expect(ada.secrets.load("groups.\(name)") != nil)
        #expect(try ada.files.load("groups/\(name)") != nil)
    }

    @Test("Records waiting for earlier ones are still waiting after a restart")
    func keepsWaitingRecords() async throws {
        let report = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        try await deliver(report, to: [bob])
        let first = try await ada.store.apply(.rename("Bouldering"), to: report.state.id)
        let second = try await ada.store.apply(.rename("Trad"), to: report.state.id)
        #expect(try await bob.receiveAccepting(try delivery(in: second, for: bob).data).isMissingChanges)

        let restarted = bob.restarted()
        let filled = try await restarted.receiveAccepting(try delivery(in: first, for: bob).data)

        #expect(!filled.isMissingChanges)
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
        #expect(try ada.files.contentsOfDirectory(at: "").isEmpty)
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

    @Test("One damaged group leaves the others listed and streamed, and is reported apart")
    func skipsDamagedGroups() async throws {
        let kept = try await ada.store.create(named: "Kept", members: [])
        let damaged = try await ada.store.create(named: "Damaged", members: [])
        try ada.files.save(Data([1, 2, 3]), to: "groups/\(damaged.state.id.hexEncodedString())")
        let restarted = ada.restarted()

        #expect(try await restarted.store.groups() == [kept.state])
        #expect(try await restarted.store.unreadableGroups() == [damaged.state.id])
        let stream = try await restarted.store.updates()
        var iterator = stream.makeAsyncIterator()
        #expect(await iterator.next() == [kept.state])
        let renamed = try await restarted.store.apply(.rename("Still here"), to: kept.state.id)
        #expect(await iterator.next() == [renamed.state])
    }

    @Test("A group whose keys are damaged stays listed, is reported apart, and throws from the calls that use them")
    func reportsDamagedKeys() async throws {
        let kept = try await ada.store.create(named: "Kept", members: [])
        let damaged = try await ada.store.create(named: "Damaged", members: [])
        let secretKey = await ada.store.secretKey(for: damaged.state.id)
        ada.secrets.save(Data(), to: secretKey)
        let restarted = ada.restarted()

        #expect(Set(try await restarted.store.groups()) == [kept.state, damaged.state])
        #expect(try await restarted.store.unreadableGroups() == [damaged.state.id])
        await #expect(throws: GroupsError.malformedStoredData) {
            try await restarted.store.seal(Data("hi".utf8), in: damaged.state.id)
        }
    }

    @Test("Reporting unreadable groups reads their keys, so it throws while the secret store is locked")
    func reportingUnreadableGroupsNeedsKeys() async throws {
        let secrets = SwitchableSecretStore()
        let store = GroupStore(identity: ada.identity, files: ada.files, secrets: secrets, now: clock.reading)
        _ = try await store.create(named: "Climbing", members: [])
        let restarted = GroupStore(identity: ada.identity, files: ada.files, secrets: secrets, now: clock.reading)
        secrets.isAvailable = false

        await #expect(throws: SwitchableSecretStore.Unavailable.self) { try await restarted.unreadableGroups() }
        secrets.isAvailable = true
        #expect(try await restarted.unreadableGroups().isEmpty)
    }

    @Test("Listing groups reads no keys, so it works while the secret store is locked")
    func listsWithoutKeys() async throws {
        let secrets = SwitchableSecretStore()
        let store = GroupStore(identity: ada.identity, files: ada.files, secrets: secrets, now: clock.reading)
        let report = try await store.create(named: "Climbing", members: [])
        let restarted = GroupStore(identity: ada.identity, files: ada.files, secrets: secrets, now: clock.reading)
        secrets.isAvailable = false

        #expect(try await restarted.groups() == [report.state])
        #expect(try await restarted.load(report.state.id) == report.state)
        await #expect(throws: SwitchableSecretStore.Unavailable.self) {
            try await restarted.seal(Data("hi".utf8), in: report.state.id)
        }
    }

    @Test("A new group whose keys can't be saved leaves no file behind")
    func savesNewGroupsWhole() async throws {
        let secrets = SwitchableSecretStore()
        secrets.isAvailable = false
        let store = GroupStore(identity: ada.identity, files: ada.files, secrets: secrets, now: clock.reading)

        await #expect(throws: SwitchableSecretStore.Unavailable.self) {
            try await store.create(named: "Climbing", members: [bob.publicIdentity])
        }
        #expect(try ada.files.contentsOfDirectory(at: "groups").isEmpty)
    }

    @Test("The updates stream finishes when the store goes")
    func finishesUpdatesWithTheStore() async throws {
        var store: GroupStore? = GroupStore(identity: ada.identity, files: ada.files, secrets: ada.secrets)
        let stream = try await store?.updates()
        var iterator = try #require(stream).makeAsyncIterator()
        #expect(await iterator.next() == [])

        store = nil

        #expect(await iterator.next() == nil)
    }

    @Test("A namespace is one name of letters, digits, hyphens or underscores")
    func validatesNamespaces() {
        for namespace in ["groups", "work-2", "team_a"] {
            #expect(GroupStore.isValidNamespace(namespace))
        }
        for namespace in ["", "a/b", ".hidden", "grüppen", "a b"] {
            #expect(!GroupStore.isValidNamespace(namespace))
        }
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
