import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import Testing

/// Transports that store and forward deliver messages more than once, and out of order: every message is applied once,
/// and an acceptance counts only for the request it answers.
struct ContactStoreRedeliveryTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device

    init() {
        ada = Device("Ada", clock: clock)
        bob = Device("Bob", clock: clock)
    }

    /// Ada asks Bob, Bob accepts, and Ada receives his acceptance: contacts on both sides.
    func becomeContacts() async throws -> ContactMessage {
        _ = try await ada.asks(bob)
        let (_, acceptance) = try await bob.store.acceptRequest(from: ada.id)
        _ = try #require(try await ada.store.receive(acceptance.data).addedContact)
        return acceptance
    }

    // MARK: Acceptances

    @Test("A copy of an old acceptance, after you remove the contact, changes nothing")
    func oldAcceptanceAfterRemoving() async throws {
        let acceptance = try await becomeContacts()
        try await ada.store.remove(bob.id)
        #expect(try await ada.store.receive(acceptance.data).ignoredReason == .duplicate)
        #expect(try await ada.store.snapshot().requests.isEmpty)
        #expect(try await ada.store.load(bob.id) == nil)
    }

    @Test("A copy of an old acceptance doesn't complete a newer request the other person never saw")
    func oldAcceptanceWithNewerRequest() async throws {
        let acceptance = try await becomeContacts()
        try await ada.store.remove(bob.id)
        clock.advance(by: 1)
        _ = try await ada.store.makeRequest(to: bob.publicIdentity) // Never delivered.
        #expect(try await ada.store.receive(acceptance.data).ignoredReason == .duplicate)
        #expect(try await ada.store.load(bob.id) == nil)
        #expect(try await ada.store.snapshot().requests.map(\.direction) == [.outgoing])
    }

    @Test("An acceptance first delivered after its request was answered another way, and the contact removed, is old")
    func acceptanceOfAnAnsweredRequest() async throws {
        let fromAda = try await ada.store.makeRequest(to: bob.publicIdentity)
        let fromBob = try await bob.store.makeRequest(to: ada.publicIdentity)
        let bobsAcceptance = try #require(try await bob.store.receive(fromAda.data).addedContact?.reply)
        _ = try #require(try await ada.store.receive(fromBob.data).addedContact)
        try await ada.store.remove(bob.id)
        clock.advance(by: 1)
        _ = try await ada.store.makeRequest(to: bob.publicIdentity)

        #expect(try await ada.store.receive(bobsAcceptance.data).ignoredReason == .duplicate)
        #expect(try await ada.store.load(bob.id) == nil)
    }

    @Test("An acceptance of a request you never sent its sender is ignored, every time, and not remembered")
    func acceptanceOfAnUnknownRequest() async throws {
        _ = try await ada.store.makeRequest(to: bob.publicIdentity)
        let data = try MessageForge.message(.acceptance, from: bob.identity, to: ada.publicIdentity, date: clock.now)
        #expect(try await ada.store.receive(data).ignoredReason == .unknownRequest)
        #expect(try await ada.store.load(bob.id) == nil)
        #expect(try await ada.store.receive(data).ignoredReason == .unknownRequest)
        #expect(try StoredContacts.decode(try #require(ada.files["contacts"])).handledAcceptances.isEmpty)
    }

    // MARK: Requests

    @Test("A flood of requests from one person doesn't bring back a request you declined from another")
    func floodFromOnePersonKeepsADecline() async throws {
        let message = try await bob.store.makeRequest(to: ada.publicIdentity)
        _ = try await ada.store.receive(message.data)
        try await ada.store.declineRequest(from: bob.id)

        // Each of these takes the place of the one before it, so Ada's list shows one request whatever comes.
        clock.advance(by: 1)
        let flooder = Identity()
        for _ in 0...ada.limits.maximumRememberedMessages {
            let data = try MessageForge.message(.request, from: flooder, to: ada.publicIdentity, date: clock.now)
            _ = try await ada.store.receive(data)
        }
        #expect(try await ada.store.snapshot().requests.map(\.id) == [flooder.fingerprint])

        #expect(try await ada.store.receive(message.data).ignoredReason == .duplicate)
        #expect(try await ada.store.snapshot().requests.map(\.id) == [flooder.fingerprint])
    }

    @Test("A request older than one you declined from the same person, arriving late, changes nothing")
    func olderRequestAfterADecline() async throws {
        let older = try await bob.store.makeRequest(to: ada.publicIdentity) // Delivered late.
        clock.advance(by: 1)
        try await bob.store.cancelRequest(to: ada.id)
        let newer = try await bob.store.makeRequest(to: ada.publicIdentity)
        _ = try await ada.store.receive(newer.data)
        try await ada.store.declineRequest(from: bob.id)

        #expect(try await ada.store.receive(older.data).ignoredReason == .duplicate)
        #expect(try await ada.store.snapshot().requests.isEmpty)
    }

    @Test("An acceptance of a request that your newer one replaced still makes the contact")
    func acceptanceOfAReplacedRequest() async throws {
        let plain = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await ada.store.makeRequest(using: try bob.invite())
        _ = try await bob.store.receive(plain.data)
        let (_, acceptance) = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await ada.store.receive(acceptance.data).addedContact?.contact.id == bob.id)
        #expect(try await ada.store.snapshot().requests.isEmpty)
    }

    @Test("An acceptance delivered twice makes the contact once")
    func acceptanceDeliveredTwice() async throws {
        let acceptance = try await becomeContacts()
        #expect(try await ada.store.receive(acceptance.data).ignoredReason == .duplicate)
        #expect(try await ada.store.snapshot().contacts.count == 1)
    }

    // MARK: Profiles

    @Test("An older copy of a contact's request, arriving after a newer one, brings back neither profile nor reply")
    func olderCopyKeepsNewerProfile() async throws {
        let first = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(first.data)
        _ = try await bob.store.acceptRequest(from: ada.id) // The acceptance never reaches Ada.

        clock.advance(by: 1)
        let mailbox = Data("new mailbox".utf8)
        await ada.store.setProfile(try Profile(name: "Ada Lovelace", appData: mailbox))
        let retry = try await ada.store.makeRequest(to: bob.publicIdentity)
        #expect(try await bob.store.receive(retry.data).contactAskingAgain?.contact.profile.appData == mailbox)

        #expect(try await bob.store.receive(first.data).ignoredReason == .duplicate)
        let contact = try #require(try await bob.store.load(ada.id))
        #expect(contact.profile.name == "Ada Lovelace")
        #expect(contact.profile.appData == mailbox)
    }

    @Test("An older acceptance from a contact doesn't bring back their older profile")
    func olderAcceptanceKeepsNewerProfile() async throws {
        _ = try await becomeContacts()
        // Ada asks again twice; Bob answers each, with his profile at the time, and the answers arrive the wrong way
        // round.
        clock.advance(by: 1)
        let second = try await ada.store.makeRequest(to: bob.publicIdentity)
        let olderAnswer = try #require(try await bob.store.receive(second.data).contactAskingAgain?.reply)
        clock.advance(by: 1)
        await bob.store.setProfile(Profile(name: "Robert"))
        let third = try await ada.store.makeRequest(to: bob.publicIdentity)
        let newerAnswer = try #require(try await bob.store.receive(third.data).contactAskingAgain?.reply)

        _ = try await ada.store.receive(newerAnswer.data)
        _ = try await ada.store.receive(olderAnswer.data)
        #expect(try await ada.store.load(bob.id)?.profile.name == "Robert")
    }

    @Test("What a contact's profile came in, and when, is there after a restart")
    func profileDatesSurviveRestart() async throws {
        let first = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(first.data)
        _ = try await bob.store.acceptRequest(from: ada.id)
        let restarted = bob.restarted()
        #expect(try await restarted.store.receive(first.data).ignoredReason == .duplicate)
    }

    // MARK: Saving

    @Test("Saving someone whose request waits ends their request, without telling them")
    func savingEndsTheirRequest() async throws {
        _ = try await ada.asks(bob)
        try await bob.store.save(Contact(publicIdentity: ada.publicIdentity, dateAdded: clock.now))
        #expect(try await bob.store.snapshot().requests.isEmpty)
        await #expect(throws: ContactsError.notFound) { try await bob.store.acceptRequest(from: ada.id) }
        #expect(try await ada.store.snapshot().requests.count == 1, "Ada's request still waits on her side")
    }

    @Test("Saving someone you asked ends your request; their acceptance then changes nothing more")
    func savingEndsYourRequest() async throws {
        _ = try await ada.asks(bob)
        try await ada.store.save(Contact(publicIdentity: bob.publicIdentity, dateAdded: clock.now))
        #expect(try await ada.store.snapshot().requests.isEmpty)
        let (_, acceptance) = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await ada.store.receive(acceptance.data).ignoredReason == .duplicate)
        #expect(try await ada.store.load(bob.id)?.profile.name == "Bob", "the acceptance brings their profile")
    }
}
