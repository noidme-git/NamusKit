import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import Testing

/// How long requests last, how many wait, and the invites they come with.
struct ContactStoreRequestLifetimeTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device

    init() {
        ada = Device("Ada", clock: clock)
        bob = Device("Bob", clock: clock)
    }

    // MARK: Replacing, expiring and dropping

    @Test("A newer request from someone takes the place of their older one, which can't come back")
    func newerRequestReplaces() async throws {
        let older = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(older.data)
        clock.advance(by: 10)
        try await ada.store.cancelRequest(to: bob.id)
        await ada.store.setProfile(Profile(name: "Ada L."))
        let newer = try await ada.store.makeRequest(to: bob.publicIdentity)

        let request = try #require(try await bob.store.receive(newer.data).receivedRequest)
        #expect(request.profile.name == "Ada L.")
        #expect(try await bob.store.snapshot().requests == [request])
        #expect(try await bob.store.receive(older.data).ignoredReason == .duplicate)
    }

    @Test("An older request arriving after a newer one changes nothing")
    func olderRequestArrivingLate() async throws {
        let older = try await ada.store.makeRequest(to: bob.publicIdentity)
        clock.advance(by: 10)
        try await ada.store.cancelRequest(to: bob.id)
        let newer = try await ada.store.makeRequest(to: bob.publicIdentity)

        let request = try #require(try await bob.store.receive(newer.data).receivedRequest)
        #expect(try await bob.store.receive(older.data).ignoredReason == .duplicate)
        #expect(try await bob.store.snapshot().requests == [request])
    }

    @Test("Requests both ways expire after the request lifetime")
    func requestsExpire() async throws {
        let limits = ContactStore.Limits(requestLifetime: .seconds(3_600))
        let ada = Device("Ada", clock: clock, limits: limits)
        let bob = Device("Bob", clock: clock, limits: limits)
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(message.data)

        clock.advance(by: 3_599)
        #expect(try await ada.store.snapshot().requests.count == 1)
        #expect(try await bob.store.snapshot().requests.count == 1)
        clock.advance(by: 1)
        #expect(try await ada.store.snapshot().requests.isEmpty)
        #expect(try await bob.store.snapshot().requests.isEmpty)
    }

    @Test("A message dated longer ago than the request lifetime is ignored")
    func oldMessagesAreIgnored() async throws {
        let limits = ContactStore.Limits(requestLifetime: .seconds(3_600))
        let bob = Device("Bob", clock: clock, limits: limits)
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        clock.advance(by: 3_600)
        #expect(try await bob.store.receive(message.data).ignoredReason == .expired)
    }

    @Test("Only the newest requests from others are kept; the oldest go, and don't come back")
    func oldestRequestsAreDropped() async throws {
        let bob = Device("Bob", clock: clock, limits: ContactStore.Limits(maximumIncomingRequests: 2))
        let carol = Device("Carol", clock: clock)
        let dan = Device("Dan", clock: clock)
        let first = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await bob.store.receive(first.data)
        clock.advance(by: 1)
        _ = try await bob.store.receive(try await carol.store.makeRequest(to: bob.publicIdentity).data)
        clock.advance(by: 1)
        _ = try await bob.store.receive(try await dan.store.makeRequest(to: bob.publicIdentity).data)

        #expect(try await bob.store.snapshot().requests.map(\.id) == [dan.id, carol.id])
        #expect(try await bob.store.receive(first.data).ignoredReason == .duplicate)
    }

    @Test("Your own requests are never dropped for room")
    func ownRequestsStay() async throws {
        let ada = Device("Ada", clock: clock, limits: ContactStore.Limits(maximumIncomingRequests: 1))
        let carol = Device("Carol", clock: clock)
        let dan = Device("Dan", clock: clock)
        _ = try await ada.store.makeRequest(to: bob.publicIdentity)
        _ = try await ada.store.receive(try await carol.store.makeRequest(to: ada.publicIdentity).data)
        _ = try await ada.store.receive(try await dan.store.makeRequest(to: ada.publicIdentity).data)
        let requests = try await ada.store.snapshot().requests
        #expect(requests.filter { $0.direction == .outgoing }.map(\.id) == [bob.id])
        #expect(requests.filter { $0.direction == .incoming }.map(\.id) == [dan.id])
    }

    // MARK: Invites

    @Test("A request made with one of your invites says so")
    func invitedRequest() async throws {
        let invite = try bob.invite()
        let message = try await ada.store.makeRequest(using: invite)
        let request = try #require(try await bob.store.receive(message.data).receivedRequest)
        #expect(request.invite == invite)
        let sent = try await ada.store.snapshot().requests
        #expect(sent.first?.invite == invite)
        #expect(sent.first?.profile == invite.profile)
    }

    @Test("An invite that expired before the request arrived doesn't count")
    func expiredInviteDoesNotCount() async throws {
        let invite = try bob.invite(lasting: 60)
        let message = try await ada.store.makeRequest(using: invite)
        clock.advance(by: 60)
        let request = try #require(try await bob.store.receive(message.data).receivedRequest)
        #expect(request.invite == nil)
    }

    @Test("Someone else's invite in a request doesn't count")
    func someoneElsesInviteDoesNotCount() async throws {
        let carol = Device("Carol", clock: clock)
        let data = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            date: clock.now,
            invite: try carol.invite()
        )
        let request = try #require(try await bob.store.receive(data).receivedRequest)
        #expect(request.invite == nil)
    }

    @Test("A newer request keeps the invite the one it replaces came with")
    func newerRequestKeepsTheInvite() async throws {
        let invite = try bob.invite()
        _ = try await bob.store.receive(try await ada.store.makeRequest(using: invite).data)
        clock.advance(by: 1)
        let data = try MessageForge.message(.request, from: ada.identity, to: bob.publicIdentity, date: clock.now)
        let request = try #require(try await bob.store.receive(data).receivedRequest)
        #expect(request.invite == invite)
    }

    @Test("Scanning an invite in person makes the contact verified; opening a link doesn't", arguments: [true, false])
    func inPersonVerifies(inPerson: Bool) async throws {
        let message = try await ada.store.makeRequest(using: try bob.invite(), inPerson: inPerson)
        _ = try await bob.store.receive(message.data)
        let (adaAtBob, reply) = try await bob.store.acceptRequest(from: ada.id)
        let added = try #require(try await ada.store.receive(reply.data).addedContact)
        #expect(added.contact.isVerified == inPerson)
        #expect(adaAtBob.isVerified == false, "Bob only knows Ada from what arrived")
    }

    @Test("Asking again with an invite replaces the waiting request, so the invite reaches them")
    func askingAgainWithAnInvite() async throws {
        let plain = try await ada.store.makeRequest(to: bob.publicIdentity)
        let invite = try bob.invite()
        let invited = try await ada.store.makeRequest(using: invite, inPerson: true)
        #expect(try await ada.store.snapshot().requests.count == 1)

        _ = try await bob.store.receive(plain.data)
        let request = try #require(try await bob.store.receive(invited.data).receivedRequest)
        #expect(request.invite == invite)
        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await ada.store.receive(reply.data).addedContact?.contact.isVerified == true)
    }

    @Test("Scanning in person after asking with the same invite verifies the contact the request makes")
    func scanningLaterVerifies() async throws {
        let invite = try bob.invite()
        let first = try await ada.store.makeRequest(using: invite)
        let second = try await ada.store.makeRequest(using: invite, inPerson: true)
        _ = try await bob.store.receive(first.data)
        #expect(try await bob.store.receive(second.data).ignoredReason == .duplicate, "it's the same request")
        let (_, reply) = try await bob.store.acceptRequest(from: ada.id)
        #expect(try await ada.store.receive(reply.data).addedContact?.contact.isVerified == true)
    }

    @Test("A snapshot says when its first pending request expires")
    func nextExpirationDate() async throws {
        #expect(try await ada.store.snapshot().nextExpirationDate == nil)
        let start = clock.now
        _ = try await ada.store.makeRequest(to: bob.publicIdentity)
        clock.advance(by: 10)
        let carol = Device("Carol", clock: clock)
        _ = try await ada.store.receive(try await carol.store.makeRequest(to: ada.publicIdentity).data)
        let lifetime: TimeInterval = 30 * 24 * 60 * 60
        #expect(try await ada.store.snapshot().nextExpirationDate == start.addingTimeInterval(lifetime))
        try await ada.store.cancelRequest(to: bob.id)
        #expect(try await ada.store.snapshot().nextExpirationDate == clock.now.addingTimeInterval(lifetime))
    }

    // MARK: Messages from yourself

    @Test("A message from yourself is refused")
    func ownMessages() async throws {
        let data = try MessageForge.message(.request, from: ada.identity, to: ada.publicIdentity, date: clock.now)
        await #expect(throws: ContactsError.ownIdentity) {
            try await ada.store.receive(data)
        }
    }
}
