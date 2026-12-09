import Foundation
import NamusKitContacts
import NamusKitIdentity
import Testing

/// Blocking and unblocking: what a store ignores from someone, and what it keeps.
struct ContactStoreBlockingTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device

    init() {
        ada = Device("Ada", clock: clock)
        bob = Device("Bob", clock: clock)
    }

    @Test("Blocking ends their request, and their messages are ignored after")
    func blockingTheSender() async throws {
        _ = try await ada.asks(bob)
        try await bob.store.block(ada.id)
        #expect(try await bob.store.snapshot().requests.isEmpty)
        #expect(try await bob.store.isBlocked(ada.id))
        #expect(try await bob.store.snapshot().blockedIDs == [ada.id])

        try await ada.store.cancelRequest(to: bob.id)
        let fresh = try await ada.store.makeRequest(to: bob.publicIdentity)
        #expect(try await bob.store.receive(fresh.data).ignoredReason == .blocked)
    }

    @Test("Blocking someone you asked ends your request, and their acceptance is ignored")
    func blockingSomeoneAsked() async throws {
        _ = try await ada.asks(bob)
        try await ada.store.block(bob.id)
        #expect(try await ada.store.snapshot().requests.isEmpty)
        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await ada.store.receive(reply.data).ignoredReason == .blocked)
        #expect(try await ada.store.load(bob.id) == nil)
    }

    @Test("Unblocking lets their requests wait for you again")
    func unblocking() async throws {
        try await bob.store.block(ada.id)
        try await bob.store.unblock(ada.id)
        #expect(try await bob.store.isBlocked(ada.id) == false)
        _ = try await ada.asks(bob)
    }

    @Test("A contact you block stays a contact, and their requests are ignored")
    func blockingAContact() async throws {
        try await bob.store.save(Contact(publicIdentity: ada.publicIdentity, dateAdded: clock.now))
        try await bob.store.block(ada.id)
        #expect(try await bob.store.load(ada.id) != nil)
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        #expect(try await bob.store.receive(message.data).ignoredReason == .blocked)
    }

    @Test("The block list refuses more than its limit rather than unblocking anyone")
    func blockListFull() async throws {
        let store = ContactStore(
            identity: Identity(),
            files: TestFileStore(),
            limits: ContactStore.Limits(maximumBlockedIDs: 1),
            now: clock.reading
        )
        try await store.block(ada.id)
        await #expect(throws: ContactsError.blockListFull) {
            try await store.block(bob.id)
        }
        #expect(try await store.snapshot().blockedIDs == [ada.id])
        try await store.block(ada.id) // Blocking again someone blocked needs no room.
    }

    @Test("You can't block yourself")
    func blockingYourself() async throws {
        await #expect(throws: ContactsError.ownIdentity) {
            try await ada.store.block(ada.id)
        }
    }
}
