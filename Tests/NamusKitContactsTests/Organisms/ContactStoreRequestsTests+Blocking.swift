import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import Testing

extension ContactStoreRequestsTests {
    // MARK: Blocking

    /// A store of `device`'s identity, on `files`, new ones by default, that asks `blocked` whom its person blocks.
    func store(
        of device: Device,
        blocking blocked: BlockedPeople,
        files: TestFileStore = TestFileStore()
    ) -> ContactStore {
        ContactStore(
            identity: device.identity,
            files: files,
            now: clock.reading,
            isBlocked: { blocked.contains($0) }
        )
    }

    @Test("A store given no block check blocks nobody")
    func nobodyBlockedByDefault() async throws {
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        #expect(try await bob.store.receive(message.data).receivedRequest?.id == ada.id)
        let answer = try await bob.store.makeRequest(to: ada.publicIdentity)
        #expect(try await ada.store.receive(answer.data).addedContact?.contact.id == bob.id)
    }

    @Test("Asking someone the app blocks is refused, by key or by invite")
    func askingSomeoneBlocked() async throws {
        let adas = store(of: ada, blocking: BlockedPeople([bob.id]))
        await #expect(throws: ContactsError.blocked) { try await adas.makeRequest(to: bob.publicIdentity) }
        let invite = try bob.invite()
        await #expect(throws: ContactsError.blocked) { try await adas.makeRequest(using: invite) }
        #expect(try await adas.snapshot().requests.isEmpty)
    }

    @Test("A request from someone the app blocks is ignored, and waits once they're unblocked")
    func requestFromSomeoneBlocked() async throws {
        let blocked = BlockedPeople([ada.id])
        let bobs = store(of: bob, blocking: blocked)
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        #expect(try await bobs.receive(message.data).ignoredReason == .blocked)
        #expect(try await bobs.snapshot().requests.isEmpty)

        blocked.unblock(ada.id)
        #expect(try await bobs.receive(message.data).receivedRequest?.id == ada.id)
    }

    @Test("An acceptance from someone the app blocks is ignored, and makes no contact")
    func acceptanceFromSomeoneBlocked() async throws {
        let blocked = BlockedPeople()
        let adas = store(of: ada, blocking: blocked)
        let request = try await adas.makeRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(request.data)
        blocked.block(bob.id)

        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await adas.receive(reply.data).ignoredReason == .blocked)
        #expect(try await adas.load(bob.id) == nil)
    }

    @Test("Requests waiting either way with someone the app comes to block end; a contact stays a contact")
    func requestsEndOnceBlocked() async throws {
        let cat = Device("Cat", clock: clock)
        let blocked = BlockedPeople()
        let bobs = store(of: bob, blocking: blocked)
        _ = try await bobs.receive(try await ada.store.makeRequest(to: bob.publicIdentity).data)
        _ = try await bobs.makeRequest(to: cat.publicIdentity)
        let dan = Identity()
        try await bobs.save(Contact(publicIdentity: dan.publicIdentity, dateAdded: clock.now))
        #expect(try await bobs.snapshot().requests.count == 2)

        blocked.block(ada.id)
        blocked.block(cat.id)
        blocked.block(dan.fingerprint)
        #expect(try await bobs.snapshot().requests.isEmpty)
        await #expect(throws: ContactsError.notFound) { try await bobs.acceptRequest(from: ada.id) }
        #expect(try await bobs.load(dan.fingerprint) != nil)
    }

    @Test("A request a block ended stays ended once the store starts again, though the block was lifted")
    func requestEndedByBlockIsSaved() async throws {
        let files = TestFileStore()
        let blocked = BlockedPeople()
        let bobs = store(of: bob, blocking: blocked, files: files)
        _ = try await bobs.receive(try await ada.store.makeRequest(to: bob.publicIdentity).data)

        blocked.block(ada.id)
        #expect(try await bobs.snapshot().requests.isEmpty)
        blocked.unblock(ada.id)

        let restarted = store(of: bob, blocking: blocked, files: files)
        #expect(try await restarted.snapshot().requests.isEmpty)
    }

    @Test("Reading while the file can't be written still ends a blocked person's request, and the next change saves it")
    func requestEndedByBlockWithoutWrites() async throws {
        let files = TestFileStore()
        let blocked = BlockedPeople()
        let bobs = store(of: bob, blocking: blocked, files: files)
        _ = try await bobs.receive(try await ada.store.makeRequest(to: bob.publicIdentity).data)

        files.refusesWrites = true
        blocked.block(ada.id)
        #expect(try await bobs.snapshot().requests.isEmpty)
        files.refusesWrites = false
        blocked.unblock(ada.id)
        try await bobs.save(Contact(publicIdentity: Identity().publicIdentity, dateAdded: clock.now))

        let restarted = store(of: bob, blocking: blocked, files: files)
        #expect(try await restarted.snapshot().requests.isEmpty)
    }
}
