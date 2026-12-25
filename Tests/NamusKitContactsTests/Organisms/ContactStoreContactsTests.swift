import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import Testing

struct ContactStoreContactsTests {
    let clock = TestClock()
    let ada: Device

    init() {
        ada = Device("Ada", clock: clock)
    }

    func contact(named name: String, addedAt offset: TimeInterval = 0) -> Contact {
        Contact(
            publicIdentity: Identity().publicIdentity,
            profile: Profile(name: name),
            dateAdded: clock.now.addingTimeInterval(offset)
        )
    }

    @Test("An empty store has nothing in it")
    func emptyStore() async throws {
        #expect(try await ada.store.snapshot() == ContactStore.Snapshot())
        #expect(try await ada.store.load(Identity().fingerprint) == nil)
    }

    @Test("A saved contact loads back")
    func saveAndLoad() async throws {
        let grace = contact(named: "Grace")
        try await ada.store.save(grace)
        #expect(try await ada.store.load(grace.id) == grace)
        #expect(try await ada.store.snapshot().contacts == [grace])
    }

    @Test("Saving a contact with the same ID replaces it")
    func saveReplaces() async throws {
        var grace = contact(named: "Grace")
        try await ada.store.save(grace)
        grace.nickname = "G"
        try await ada.store.save(grace)
        #expect(try await ada.store.snapshot().contacts == [grace])
    }

    @Test("The store gives the public half of the identity it was given, at once")
    func ownIdentity() {
        #expect(ada.store.ownIdentity == ada.publicIdentity)
    }

    @Test("You can't save yourself as a contact")
    func savingYourself() async throws {
        await #expect(throws: ContactsError.ownIdentity) {
            try await ada.store.save(Contact(publicIdentity: ada.publicIdentity, dateAdded: clock.now))
        }
    }

    @Test("Contacts come in the order they were added")
    func order() async throws {
        let later = contact(named: "Later", addedAt: 10)
        let earlier = contact(named: "Earlier", addedAt: -10)
        try await ada.store.save(later)
        try await ada.store.save(earlier)
        #expect(try await ada.store.snapshot().contacts == [earlier, later])
    }

    @Test("Updating changes a contact in place and returns it")
    func updating() async throws {
        let grace = contact(named: "Grace")
        try await ada.store.save(grace)
        let updated = try await ada.store.update(grace.id) { contact in
            contact.nickname = "  Aunt\u{202E} G "
            contact.isVerified = true
        }
        #expect(updated.nickname == "Aunt G")
        #expect(updated.isVerified)
        #expect(updated.dateAdded == grace.dateAdded)
        #expect(try await ada.store.load(grace.id) == updated)
    }

    @Test("Updating someone who isn't a contact throws")
    func updatingNobody() async throws {
        await #expect(throws: ContactsError.notFound) {
            try await ada.store.update(Identity().fingerprint) { $0.isVerified = true }
        }
    }

    @Test("Removing a contact removes it; removing nobody does nothing")
    func removing() async throws {
        let grace = contact(named: "Grace")
        try await ada.store.save(grace)
        try await ada.store.remove(grace.id)
        #expect(try await ada.store.load(grace.id) == nil)
        let saves = ada.files.saveCount
        try await ada.store.remove(grace.id)
        #expect(ada.files.saveCount == saves)
    }

    @Test("Removing a contact takes back the request you sent them")
    func removingTakesBackYourRequest() async throws {
        let bob = Device("Bob", clock: clock)
        try await ada.store.save(Contact(publicIdentity: bob.publicIdentity, dateAdded: clock.now))
        _ = try await ada.store.makeRequest(to: bob.publicIdentity)
        try await ada.store.remove(bob.id)
        #expect(try await ada.store.snapshot().requests.isEmpty)
    }

    @Test("Updates start with the contents now, then follow every change")
    func updates() async throws {
        let grace = contact(named: "Grace")
        var snapshots = try await ada.store.updates().makeAsyncIterator()
        #expect(await snapshots.next() == ContactStore.Snapshot())

        try await ada.store.save(grace)
        #expect(await snapshots.next()?.contacts == [grace])

        let bob = Identity().publicIdentity
        _ = try await ada.store.makeRequest(to: bob)
        #expect(await snapshots.next()?.requests.map(\.publicIdentity) == [bob])
    }

    @Test("A slow reader of updates gets the newest contents, not every step")
    func updatesKeepTheNewest() async throws {
        let stream = try await ada.store.updates()
        let first = contact(named: "First")
        let second = contact(named: "Second", addedAt: 1)
        try await ada.store.save(first)
        try await ada.store.save(second)
        var snapshots = stream.makeAsyncIterator()
        #expect(await snapshots.next()?.contacts == [first, second])
    }

    @Test("Removing everything empties the store and tells the readers")
    func removingAll() async throws {
        try await ada.store.save(contact(named: "Grace"))
        _ = try await ada.store.makeRequest(to: Identity().publicIdentity)
        var snapshots = try await ada.store.updates().makeAsyncIterator()
        _ = await snapshots.next()

        try await ada.store.removeAll()
        #expect(await snapshots.next() == ContactStore.Snapshot())
        #expect(try await ada.store.snapshot() == ContactStore.Snapshot())
        #expect(ada.files["contacts"] == nil)
    }

    @Test("The store's wipe step empties it when the app's data wipe runs")
    func wipeStep() async throws {
        try await ada.store.save(contact(named: "Grace"))
        var registry = Registry()
        ada.store.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        #expect(steps.map(\.id) == ["contacts:contacts"])

        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
        #expect(report.isComplete)
        #expect(try await ada.store.snapshot() == ContactStore.Snapshot())
    }

    @Test("Two stores on different files register two wipe steps")
    func twoWipeSteps() {
        let first = ContactStore(identity: Identity(), files: TestFileStore(), path: "work/contacts")
        let second = ContactStore(identity: Identity(), files: TestFileStore(), path: "home/contacts")
        var registry = Registry()
        first.register(into: &registry)
        second.register(into: &registry)
        let ids = registry.entries(of: DataWipe.Step.self).map(\.id)
        #expect(ids == ["contacts:work/contacts", "contacts:home/contacts"])
    }
}
