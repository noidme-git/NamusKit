import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import Testing

/// Two people's devices asking and answering each other: every way a request starts and ends.
struct ContactStoreRequestsTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device

    init() {
        ada = Device("Ada", clock: clock)
        bob = Device("Bob", clock: clock)
    }

    // MARK: Asking

    @Test("A request goes to the person asked and waits there for an answer")
    func requestWaits() async throws {
        let message = try await ada.store.sendRequest(to: bob.publicIdentity, profile: Profile(name: "Bobby"))
        #expect(message.recipient == bob.publicIdentity)

        let request = try #require(try await bob.store.receive(message.data).receivedRequest)
        #expect(request.id == ada.id)
        #expect(request.direction == .incoming)
        #expect(request.publicIdentity == ada.publicIdentity)
        #expect(request.profile.name == "Ada")
        #expect(request.date == clock.now)
        #expect(request.invite == nil)
        #expect(try await bob.store.snapshot().requests == [request])

        let sent = try await ada.store.snapshot().requests
        #expect(sent.count == 1)
        #expect(sent.first?.id == bob.id)
        #expect(sent.first?.direction == .outgoing)
        #expect(sent.first?.profile.name == "Bobby")
    }

    @Test("Asking again repeats the same request, which the other side takes once")
    func askingAgainRepeats() async throws {
        let first = try await ada.store.sendRequest(to: bob.publicIdentity)
        let second = try await ada.store.sendRequest(to: bob.publicIdentity)
        #expect(first.data != second.data, "each message is sealed afresh")
        #expect(try await bob.store.receive(first.data).receivedRequest != nil)
        #expect(try await bob.store.receive(second.data).ignoredReason == .duplicate)
        #expect(try await ada.store.snapshot().requests.count == 1)
    }

    @Test("Asking yourself is refused")
    func askingYourself() async throws {
        await #expect(throws: ContactsError.ownIdentity) {
            try await ada.store.sendRequest(to: ada.publicIdentity)
        }
        let invite = try ada.invite()
        await #expect(throws: ContactsError.ownIdentity) {
            try await ada.store.sendRequest(using: invite)
        }
    }

    @Test("Asking someone you blocked is refused")
    func askingSomeoneBlocked() async throws {
        try await ada.store.block(bob.id)
        await #expect(throws: ContactsError.blocked) {
            try await ada.store.sendRequest(to: bob.publicIdentity)
        }
    }

    @Test("A profile with too much app data can't be set, and a store given one can't ask")
    func appDataTooLong() async throws {
        let tooLong = Profile(name: "Ada", appData: Data(count: Profile.maximumAppDataLength + 1))
        await #expect(throws: ContactsError.appDataTooLong) {
            try await ada.store.setProfile(tooLong)
        }
        let store = ContactStore(identity: Identity(), profile: tooLong, files: TestFileStore(), now: clock.reading)
        await #expect(throws: ContactsError.appDataTooLong) {
            try await store.sendRequest(to: bob.publicIdentity)
        }
    }

    @Test("A request carries the profile set with setProfile")
    func profileTravels() async throws {
        try await ada.store.setProfile(Profile(name: "Ada Lovelace", appData: Data([7])))
        let request = try await ada.asks(bob)
        #expect(request.profile == Profile(name: "Ada Lovelace", appData: Data([7])))
    }

    // MARK: Accepting

    @Test("Accepting a request makes each a contact of the other")
    func accepting() async throws {
        _ = try await ada.asks(bob)
        let (contact, reply) = try await bob.store.acceptRequest(from: ada.id)
        #expect(contact.id == ada.id)
        #expect(contact.profile.name == "Ada")
        #expect(contact.isVerified == false)
        #expect(contact.dateAdded == clock.now)
        #expect(reply.recipient == ada.publicIdentity)
        #expect(try await bob.store.snapshot().requests.isEmpty)
        #expect(try await bob.store.load(ada.id) == contact)

        let added = try #require(try await ada.store.receive(reply.data).addedContact)
        #expect(added.contact.id == bob.id)
        #expect(added.contact.profile.name == "Bob")
        #expect(added.reply == nil)
        #expect(try await ada.store.snapshot().requests.isEmpty)
        #expect(try await ada.store.load(bob.id) == added.contact)
    }

    @Test("Each asking the other makes them contacts on both sides, whichever arrives first")
    func crossingRequests() async throws {
        let fromAda = try await ada.store.sendRequest(to: bob.publicIdentity)
        let fromBob = try await bob.store.sendRequest(to: ada.publicIdentity)

        let atBob = try #require(try await bob.store.receive(fromAda.data).addedContact)
        let atAda = try #require(try await ada.store.receive(fromBob.data).addedContact)
        #expect(atBob.contact.id == ada.id)
        #expect(atAda.contact.id == bob.id)

        // Each answers in case the other's request was lost; the answers change nothing more.
        let bobsReply = try #require(atBob.reply)
        let adasReply = try #require(atAda.reply)
        #expect(try await ada.store.receive(bobsReply.data).ignoredReason == .duplicate)
        #expect(try await bob.store.receive(adasReply.data).ignoredReason == .duplicate)
        #expect(try await ada.store.snapshot().requests.isEmpty)
        #expect(try await bob.store.snapshot().requests.isEmpty)
    }

    @Test("Asking someone who asked you accepts their request")
    func askingBackAccepts() async throws {
        _ = try await ada.asks(bob)
        let message = try await bob.store.sendRequest(to: ada.publicIdentity)
        #expect(try await bob.store.load(ada.id) != nil)
        #expect(try await bob.store.snapshot().requests.isEmpty)
        let added = try #require(try await ada.store.receive(message.data).addedContact)
        #expect(added.contact.id == bob.id)
    }

    @Test("A contact who asks again, having lost your acceptance, gets it again")
    func contactAsksAgain() async throws {
        _ = try await ada.asks(bob)
        _ = try await bob.store.acceptRequest(from: ada.id) // The acceptance never reaches Ada.
        let again = try await ada.store.sendRequest(to: bob.publicIdentity)

        let asked = try #require(try await bob.store.receive(again.data).contactAskingAgain)
        #expect(asked.contact.id == ada.id)
        #expect(asked.reply.recipient == ada.publicIdentity)
        #expect(try await ada.store.receive(asked.reply.data).addedContact?.contact.id == bob.id)
    }

    @Test("A contact's request delivered twice is answered both times")
    func contactAnsweredEveryTime() async throws {
        let message = try await ada.store.sendRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(message.data)
        _ = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await bob.store.receive(message.data).contactAskingAgain != nil)
        #expect(try await bob.store.receive(message.data).contactAskingAgain != nil)
    }

    @Test("An acceptance from a contact updates their profile and changes nothing else")
    func acceptanceUpdatesProfile() async throws {
        _ = try await ada.asks(bob)
        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        _ = try await ada.store.receive(reply.data)

        try await bob.store.setProfile(Profile(name: "Robert"))
        let again = try await ada.store.sendRequest(to: bob.publicIdentity)
        let asked = try #require(try await bob.store.receive(again.data).contactAskingAgain)
        #expect(try await ada.store.receive(asked.reply.data).ignoredReason == .duplicate)
        #expect(try await ada.store.load(bob.id)?.profile.name == "Robert")
        #expect(try await ada.store.snapshot().requests.isEmpty)
    }

    @Test("Accepting keeps the nickname and verification of someone already a contact")
    func acceptingKeepsWhatYouKnow() async throws {
        let added = clock.now.addingTimeInterval(-100)
        try await bob.store.save(Contact(
            publicIdentity: ada.publicIdentity,
            profile: Profile(name: "Old name"),
            nickname: "Sis",
            isVerified: true,
            dateAdded: added
        ))
        let message = try await ada.store.sendRequest(to: bob.publicIdentity)
        let asked = try #require(try await bob.store.receive(message.data).contactAskingAgain)
        #expect(asked.contact.nickname == "Sis")
        #expect(asked.contact.isVerified)
        #expect(asked.contact.dateAdded == added)
        #expect(asked.contact.profile.name == "Ada")
    }

    // MARK: Declining and cancelling

    @Test("Declining is silent, and the same request delivered again changes nothing")
    func declining() async throws {
        let message = try await ada.store.sendRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(message.data)
        try await bob.store.declineRequest(from: ada.id)
        #expect(try await bob.store.snapshot().requests.isEmpty)
        #expect(try await bob.store.load(ada.id) == nil)
        #expect(try await bob.store.receive(message.data).ignoredReason == .duplicate)
        // Ada isn't told: her request still waits.
        #expect(try await ada.store.snapshot().requests.count == 1)
    }

    @Test("After a decline, a new request waits for an answer again")
    func newRequestAfterDecline() async throws {
        _ = try await ada.asks(bob)
        try await bob.store.declineRequest(from: ada.id)
        try await ada.store.cancelRequest(to: bob.id)
        let fresh = try await ada.store.sendRequest(to: bob.publicIdentity)
        #expect(try await bob.store.receive(fresh.data).receivedRequest?.id == ada.id)
    }

    @Test("Cancelling takes back a request you sent; an acceptance that comes anyway waits as their request")
    func cancelling() async throws {
        _ = try await ada.asks(bob)
        try await ada.store.cancelRequest(to: bob.id)
        #expect(try await ada.store.snapshot().requests.isEmpty)

        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        let request = try #require(try await ada.store.receive(reply.data).receivedRequest)
        #expect(request.id == bob.id)
        #expect(request.direction == .incoming)
        #expect(request.profile.name == "Bob")
        #expect(try await ada.store.load(bob.id) == nil)
    }

    @Test("Answering a request that isn't there throws, whichever way it went")
    func answeringNothing() async throws {
        await #expect(throws: ContactsError.notFound) { try await bob.store.acceptRequest(from: ada.id) }
        await #expect(throws: ContactsError.notFound) { try await bob.store.declineRequest(from: ada.id) }
        await #expect(throws: ContactsError.notFound) { try await ada.store.cancelRequest(to: bob.id) }

        _ = try await ada.asks(bob)
        // Ada's request is outgoing for her, and incoming for Bob.
        await #expect(throws: ContactsError.notFound) { try await ada.store.acceptRequest(from: bob.id) }
        await #expect(throws: ContactsError.notFound) { try await ada.store.declineRequest(from: bob.id) }
        await #expect(throws: ContactsError.notFound) { try await bob.store.cancelRequest(to: ada.id) }
    }
}
