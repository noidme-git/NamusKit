import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitContactsUI

@MainActor
@Suite("The contact list", .timeLimit(.minutes(1)))
struct ContactListModelTests {
    let world = World()

    @Test("Before it starts, the list holds nothing and says it hasn't loaded")
    func beforeStart() {
        let list = world.list()
        #expect(list.sections.isEmpty)
        #expect(list.hasLoaded == false)
        #expect(list.loadError == nil)
    }

    @Test("Starting reads the store: contacts in sections, requests either way, and the blocked")
    func start() async throws {
        try await world.addContact(Cast.bob, name: "Bob")
        try await world.addContact(Cast.ada, name: "Ada")
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        try await world.sendRequest(to: Cast.dev, name: "Dev")
        try await world.block(Cast.eve)
        let list = world.list()

        await list.start()

        #expect(list.hasLoaded)
        #expect(list.sections.map(\.title) == ["A", "B"])
        #expect(list.sections.flatMap(\.people).map(\.name) == ["Ada", "Bob"])
        #expect(list.contactCount == 2)
        #expect(list.receivedRequests.map(\.id) == [Cast.cleo.id])
        #expect(list.sentRequests.map(\.id) == [Cast.dev.id])
        #expect(list.blockedPeople.map(\.id) == [Cast.eve.id])
    }

    @Test("Each person's picture is the app's")
    func pictures() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let list = world.list()
        await list.start()
        #expect(list.sections.first?.people.first?.image?.id == "avatar-\(Cast.ada.id.hexEncodedString())")
    }

    @Test("A request that arrives while the list shows appears, with a notice when it has a contact's name")
    func liveRequests() async throws {
        try await world.addContact(Cast.ada, name: "Anya Lal")
        let list = world.list()
        await list.start()

        try await world.receiveRequest(from: Cast.eve, name: "Anya Lal")
        #expect(await eventually { list.receivedRequests.count == 1 })

        let request = try #require(list.receivedRequests.first)
        #expect(request.id == Cast.eve.id)
        #expect(request.notice?.reason == .looksLikeContact)
        #expect(request.notice?.contactID == Cast.ada.id)
        #expect(request.notice?.contactName == "Anya Lal")
    }

    @Test("A contact changed elsewhere shows changed")
    func liveChanges() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let list = world.list()
        await list.start()

        try await world.store.update(Cast.ada.id) { $0.nickname = "Aunt Ada" }
        #expect(await eventually { list.sections.first?.people.first?.name == "Aunt Ada" })
        #expect(list.sections.first?.people.first?.profileName == "Ada")
    }

    @Test("A request goes from the list once its time is up")
    func expiry() async throws {
        let world = World(limits: ContactStore.Limits(requestLifetime: .seconds(3_600)))
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let list = world.list()
        await list.start()
        #expect(list.receivedRequests.count == 1)

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(3_600) + RequestExpiryWait.margin)
        #expect(await eventually { list.receivedRequests.isEmpty })
    }

    @Test("A store that can't be read leaves the list unloaded, with the reason; starting again tries again")
    func loadFailure() async throws {
        world.files.fail([.load], with: TestFailure())
        let list = world.list()

        await list.start()
        #expect(list.hasLoaded == false)
        #expect(list.loadError == .storageFailed)

        world.files.stopFailing()
        await list.start()
        #expect(list.hasLoaded)
        #expect(list.loadError == nil)
    }

    @Test("Starting twice reads once; stopping and starting again follows the store again")
    func startStop() async throws {
        let list = world.list()
        await list.start()
        await list.start()
        list.stop()
        list.stop()

        try await world.addContact(Cast.ada, name: "Ada")
        await list.start()
        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])

        try await world.addContact(Cast.bob, name: "Bob")
        #expect(await eventually { list.contactCount == 2 })
    }

    @Test("A search keeps only the people whose names hold it; clearing it shows everyone again")
    func search() async throws {
        try await world.addContact(Cast.ada, name: "Anya Lal")
        try await world.addContact(Cast.bob, name: "Bob")
        let list = world.list()
        await list.start()

        list.searchText = "lal"
        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])
        #expect(list.sections.map(\.title) == ["A"])
        #expect(list.contactCount == 2)

        list.searchText = "   "
        #expect(list.sections.flatMap(\.people).count == 2)
    }

    @Test("A new policy orders and groups the list again")
    func policyChange() async throws {
        try await world.addContact(Cast.bob, name: "Bob")
        world.clock.advance(by: .seconds(60))
        try await world.addContact(Cast.ada, name: "Ada")
        let list = world.list()
        await list.start()

        list.policy = ContactListPolicy(sorting: .recentlyAdded, grouping: .ungrouped)
        #expect(list.sections.map(\.title) == [""])
        #expect(list.sections[0].people.map(\.name) == ["Ada", "Bob"])
    }

    @Test("Presence shows on the person's row until it's hidden")
    func presence() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let list = world.list()
        await list.start()

        list.setPresence(.online, for: Cast.ada.id)
        #expect(list.sections.first?.people.first?.presence == .online)
        list.setPresence(.hidden, for: Cast.ada.id)
        #expect(list.sections.first?.people.first?.presence == .hidden)
    }

    @Test("A blocked contact shows only among the blocked, unless the policy keeps them")
    func blockedContacts() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        try await world.block(Cast.ada)
        let list = world.list()
        await list.start()
        #expect(list.sections.isEmpty)
        #expect(list.blockedPeople.map(\.name) == ["Ada"])

        list.policy.showsBlockedContacts = true
        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])
        #expect(list.sections.first?.people.first?.isBlocked == true)
    }

    @Test("A block made elsewhere in the app shows at once, and ends a request with them; an unblock shows too")
    func liveBlocks() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let list = world.list()
        await list.start()

        try await world.block(Cast.ada)
        try await world.block(Cast.cleo)
        #expect(await eventually { list.sections.isEmpty && list.receivedRequests.isEmpty })
        #expect(Set(list.blockedPeople.map(\.id)) == [Cast.ada.id, Cast.cleo.id])
        #expect(try await world.store.snapshot().requests.isEmpty)

        await world.blocks.unblock(.person(PersonID(Cast.ada.id)))
        #expect(await eventually { list.sections.flatMap(\.people).map(\.id) == [Cast.ada.id] })
        #expect(list.blockedPeople.map(\.id) == [Cast.cleo.id])
        #expect(list.receivedRequests.isEmpty)
    }

    @Test("A stopped list follows the block list no more, and catches up when it starts again")
    func blocksWhileStopped() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let list = world.list()
        await list.start()
        list.stop()

        try await world.block(Cast.ada)
        await settle()
        #expect(list.blockedPeople.isEmpty)

        await list.start()
        #expect(list.blockedPeople.map(\.id) == [Cast.ada.id])
        #expect(list.sections.isEmpty)
    }

    @Test("A contact whose keys the app says changed carries the notice in their row, until they're verified")
    func newKeys() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let list = world.list(newKeys: [Cast.ada.id])
        await list.start()
        #expect(list.sections.first?.people.first?.notice?.reason == .keysChanged)

        try await world.store.update(Cast.ada.id) { $0.isVerified = true }
        #expect(await eventually { list.sections.first?.people.first?.notice == nil })
    }

    @Test("Reloading the people asks the app again about each of them")
    func reloadPeople() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let newKeys = Shared<Set<Fingerprint>>([])
        let list = ContactListModel(
            contacts: world.store,
            blocks: world.blocks,
            delivery: world.delivery,
            clock: world.clock,
            now: world.now,
            hasNewKeys: { newKeys.value.contains($0) }
        )
        await list.start()
        #expect(list.sections.first?.people.first?.notice == nil)

        newKeys.value = [Cast.ada.id]
        list.reloadPeople()
        #expect(list.sections.first?.people.first?.notice?.reason == .keysChanged)
    }

    @Test("A start that a stop overtakes while it reads the store follows nothing, and shows nothing")
    func stopWhileReading() async throws {
        let gate = GatedFileStore()
        let world = World(base: gate)
        try await world.addContactToFile(makeContact(Cast.ada, name: "Ada"))
        gate.holdNextLoad()
        let list = world.list()

        let starting = Task { await list.start() }
        await gate.waitForHeldLoad()
        list.stop()
        gate.release()
        await starting.value

        #expect(list.feed.isFollowing == false)
        #expect(list.hasLoaded == false)
        #expect(list.sections.isEmpty)
        let entries = world.sink.entries.filter { $0.category == "contacts-ui.list" }
        #expect(entries.contains { $0.level == .debug && $0.message.hasPrefix("Didn't follow the contacts") })

        let following = world.list()
        await following.start()
        try await world.addContact(Cast.bob, name: "Bob")
        #expect(await eventually { following.contactCount == 2 })
        #expect(list.contactCount == 0)
    }
}
