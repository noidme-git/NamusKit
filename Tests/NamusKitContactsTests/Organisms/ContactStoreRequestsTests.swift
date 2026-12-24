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
        let message = try await ada.store.makeRequest(to: bob.publicIdentity, knownProfile: Profile(name: "Bobby"))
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
        let first = try await ada.store.makeRequest(to: bob.publicIdentity)
        let second = try await ada.store.makeRequest(to: bob.publicIdentity)
        #expect(first.data != second.data, "each message is sealed afresh")
        #expect(try await bob.store.receive(first.data).receivedRequest != nil)
        #expect(try await bob.store.receive(second.data).ignoredReason == .duplicate)
        #expect(try await ada.store.snapshot().requests.count == 1)
    }

    @Test("Asking yourself is refused")
    func askingYourself() async throws {
        await #expect(throws: ContactsError.ownIdentity) {
            try await ada.store.makeRequest(to: ada.publicIdentity)
        }
        let invite = try ada.invite()
        await #expect(throws: ContactsError.ownIdentity) {
            try await ada.store.makeRequest(using: invite)
        }
    }

    @Test("A request carries the profile set with setProfile, with the most app data a profile holds")
    func profileTravels() async throws {
        let appData = Data(repeating: 7, count: Profile.maximumAppDataLength)
        let profile = try Profile(name: "Anya Lal", appData: appData)
        await ada.store.setProfile(profile)
        let request = try await ada.asks(bob)
        #expect(request.profile == profile)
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
        let fromAda = try await ada.store.makeRequest(to: bob.publicIdentity)
        let fromBob = try await bob.store.makeRequest(to: ada.publicIdentity)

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
        let message = try await bob.store.makeRequest(to: ada.publicIdentity)
        #expect(try await bob.store.load(ada.id) != nil)
        #expect(try await bob.store.snapshot().requests.isEmpty)
        let added = try #require(try await ada.store.receive(message.data).addedContact)
        #expect(added.contact.id == bob.id)
    }

    @Test("A contact who asks again, having lost your acceptance, gets it again")
    func contactAsksAgain() async throws {
        _ = try await ada.asks(bob)
        _ = try await bob.store.acceptRequest(from: ada.id) // The acceptance never reaches Ada.
        clock.advance(by: 1)
        let again = try await ada.store.makeRequest(to: bob.publicIdentity)

        let asked = try #require(try await bob.store.receive(again.data).contactAskingAgain)
        #expect(asked.contact.id == ada.id)
        #expect(asked.reply.recipient == ada.publicIdentity)
        #expect(try await ada.store.receive(asked.reply.data).addedContact?.contact.id == bob.id)
    }

    @Test("A contact's request delivered twice is answered once; a copy sent again later is answered again, once")
    func contactAnsweredOncePerCopy() async throws {
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(message.data)
        _ = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await bob.store.receive(message.data).ignoredReason == .duplicate)

        clock.advance(by: 1)
        let retry = try await ada.store.makeRequest(to: bob.publicIdentity)
        #expect(try await bob.store.receive(retry.data).contactAskingAgain != nil)
        #expect(try await bob.store.receive(retry.data).ignoredReason == .duplicate)
    }

    @Test("An acceptance from a contact updates their profile and changes nothing else")
    func acceptanceUpdatesProfile() async throws {
        _ = try await ada.asks(bob)
        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        _ = try await ada.store.receive(reply.data)

        await bob.store.setProfile(Profile(name: "Robert"))
        clock.advance(by: 1)
        let again = try await ada.store.makeRequest(to: bob.publicIdentity)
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
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        let asked = try #require(try await bob.store.receive(message.data).contactAskingAgain)
        #expect(asked.contact.nickname == "Sis")
        #expect(asked.contact.isVerified)
        #expect(asked.contact.dateAdded == added)
        #expect(asked.contact.profile.name == "Ada")
    }

    // MARK: Declining and cancelling

    @Test("Declining is silent, and the same request delivered again changes nothing")
    func declining() async throws {
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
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
        let fresh = try await ada.store.makeRequest(to: bob.publicIdentity)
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

    // MARK: Blocking

    /// A store of `device`'s identity, on files of its own, that asks `blocked` whom its person blocks.
    func store(of device: Device, blocking blocked: BlockedPeople) -> ContactStore {
        ContactStore(
            identity: device.identity,
            files: TestFileStore(),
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
}
