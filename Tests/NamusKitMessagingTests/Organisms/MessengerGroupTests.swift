import Foundation
import NamusKitCore
import NamusKitGroups
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

/// A group's messages go to its members, and come in from them, as its membership says now: NamusKitGroups' store, or
/// a membership the test sets by hand.
@Suite(.timeLimit(.minutes(1)))
struct MessengerGroupTests {
    private let now = TestNow(at(1_000))

    // MARK: Through NamusKitGroups

    /// Someone in the tests' groups: a group store on the tests' clock, and a messenger that reads membership from it,
    /// whose outbox never sends, so its items stay queued.
    private struct Member {
        let identity: Identity
        let groups: GroupStore
        let outbox: Outbox
        let messenger: Messenger

        var publicIdentity: PublicIdentity {
            identity.publicIdentity
        }
    }

    private func member() async throws -> Member {
        let identity = Identity()
        let groups = GroupStore(
            identity: identity,
            files: InMemoryFileStore(),
            secrets: InMemorySecretStore(),
            now: now.closure
        )
        let outbox = Outbox(transports: [UnreachableTransport()], store: InMemoryFileStore(), now: now.closure)
        let messenger = Messenger(
            identity: identity,
            store: try MessageStore(location: .inMemory, now: now.closure),
            outbox: outbox,
            groups: GroupStoreMembership(store: groups),
            now: now.closure
        )
        await messenger.start()
        return Member(identity: identity, groups: groups, outbox: outbox, messenger: messenger)
    }

    /// Hands each of `report`'s deliveries to the member it's for, who accepts an invitation.
    private func deliver(_ report: GroupStore.Report, to members: [Member]) async throws {
        for delivery in report.deliveries {
            guard let member = members.first(where: { $0.publicIdentity == delivery.recipient }) else { continue }
            let received = try await member.groups.receive(delivery.data)
            if let invitation = received.invitation {
                _ = try await member.groups.accept(invitation)
            }
        }
    }

    @Test func aGroupMessageGoesOnlyToWhoIsInTheGroupNow() async throws {
        let ada = try await member()
        let bob = Identity().publicIdentity
        let cat = Identity().publicIdentity
        let id = try await ada.groups.create(named: "Climbing", members: [bob, cat]).state.id
        // Taken out through the groups' own store, which nothing tells the messages' store.
        _ = try await ada.groups.apply(.remove(cat.fingerprint), to: id)

        let message = try await ada.messenger.send(Message.Body(text: "Lunch?"), in: Conversation.ID(group: id))

        #expect(message.deliveryStates == [bob.fingerprint: .queued])
        #expect(await ada.outbox.state(of: message.id.rawValue, to: bob.destination) == .queued)
        #expect(await ada.outbox.state(of: message.id.rawValue, to: cat.destination) == nil)
    }

    @Test func someoneTakenOutIsTakenInForTheGraceThenHeld() async throws {
        let ada = try await member()
        let bob = try await member()
        let cat = Identity()
        let created = try await ada.groups.create(named: "Climbing", members: [bob.publicIdentity, cat.publicIdentity])
        try await deliver(created, to: [bob])
        let id = created.state.id
        try await deliver(try await ada.groups.apply(.remove(cat.fingerprint), to: id), to: [bob])
        let group = id.hexEncodedString()
        now.advance(by: 60)

        let late = Event.message("Sent before I left", group: group, date: now.now)
        let arrival = try await bob.messenger.receive(late.sealed(from: cat, to: bob.publicIdentity))
        now.advance(by: 2 * 60 * 60)
        let past = Event.message("Still here", group: group, date: now.now)

        guard case .message(let message) = arrival else {
            Issue.record("Expected the message Cat sent within the grace, got \(arrival)")
            return
        }
        #expect(message.conversationID == Conversation.ID(group: id))
        #expect(try await bob.messenger.receive(past.sealed(from: cat, to: bob.publicIdentity)) == .deferred)
    }

    // MARK: Through a membership set by hand

    @Test func aMessageFromSomeoneNotYetInTheGroupWaitsUntilTheyAreAdded() async throws {
        let bob = try await Person.make(isSending: true, now: now)
        let cat = Identity()
        bob.join("team", with: [])
        var sent = bob.sent.makeAsyncIterator()
        let early = Event.message("Hi, I'm new", group: "team", date: now.now)
        #expect(try await bob.messenger.receive(early.sealed(from: cat, to: bob.publicIdentity)) == .deferred)
        var updates = await bob.store.updates(in: .group("team")).makeAsyncIterator()

        bob.join("team", with: [cat.publicIdentity])

        #expect(try await updates.expectNext() == .conversationSaved(Conversation(group: "team")))
        guard case .messagesSaved(let messages, _) = try await updates.expectNext() else {
            Issue.record("Expected the held message")
            return
        }
        #expect(messages.map(\.body.text) == ["Hi, I'm new"])
        let receipt = try await sent.expectNext()
        #expect(try Event.open(receipt.payload, by: cat).event.content == .receipt(.delivered, ids: [early.id]))
    }

    @Test func aGroupThisDeviceIsNotInTakesNothingInAndSendsNothing() async throws {
        let bob = try await Person.make(now: now)
        let ana = Identity()
        bob.groups.set([ana.publicIdentity], of: "team")
        let event = Event.message("Still there?", group: "team", date: now.now)

        let arrival = try await bob.messenger.receive(event.sealed(from: ana, to: bob.publicIdentity))

        #expect(arrival == .refused)
        #expect(await bob.messenger.receiptItems.isEmpty)
        await #expect(throws: MessagingError.notAMember) {
            try await bob.messenger.send(Message.Body(text: "Hello?"), in: .group("team"))
        }
        #expect(try await bob.store.loadConversation(.group("team")) == nil)
    }

    @Test func unknownKindForAGroupAnsweredOnlyWhenAdmitted() async throws {
        // An outbox that never sends, so every receipt the messenger makes stays among its receipt items.
        let bob = try await Person.make(now: now) { _ in .holdAsRequest }
        let stranger = Identity()
        bob.groups.set([Identity().publicIdentity], of: "team")
        let forTeam = Event(id: "future-1", group: "team", date: now.now, content: .unknown(kind: 99))
        let forUnheld = Event(id: "future-2", group: "unheld", date: now.now, content: .unknown(kind: 99))

        let team = try await bob.messenger.receive(forTeam.sealed(from: stranger, to: bob.publicIdentity))
        let unheld = try await bob.messenger.receive(forUnheld.sealed(from: stranger, to: bob.publicIdentity))

        #expect(team == .refused)
        #expect(unheld == .deferred)
        #expect(await bob.messenger.receiptItems.isEmpty)
        // A member's is answered.
        bob.join("crew", with: [stranger.publicIdentity])
        let forCrew = Event(id: "future-3", group: "crew", date: now.now, content: .unknown(kind: 99))
        #expect(try await bob.messenger.receive(forCrew.sealed(from: stranger, to: bob.publicIdentity)) == .unknown)
        #expect(await bob.messenger.receiptItems.count == 1)
    }

    @Test func aMessengerWithoutMembershipTakesPartInNoGroup() async throws {
        let bob = try await Person.make(takesPartInGroups: false, now: now)
        let ana = Identity()
        let event = Event.message("Hi team", group: "team", date: now.now)

        let arrival = try await bob.messenger.receive(event.sealed(from: ana, to: bob.publicIdentity))

        #expect(arrival == .refused)
        await #expect(throws: MessagingError.invalidConversation) {
            try await bob.messenger.send(Message.Body(text: "Hi"), in: .group("team"))
        }
        #expect(try await bob.store.loadConversation(.group("team")) == nil)
        #expect(await bob.messenger.followTasks.count == 1)
    }

    @Test func readReceiptsGoOnlyToThoseStillInTheGroup() async throws {
        let alice = try await Person.make(now: now)
        let ana = Identity().publicIdentity
        let ben = Identity().publicIdentity
        try await alice.store.save(Conversation(group: "team"))
        let fromAna = storedMessage("a", id: "a", in: .group("team"), author: ana.fingerprint, sentAt: 1)
        let fromBen = storedMessage("b", id: "b", in: .group("team"), author: ben.fingerprint, sentAt: 2)
        try await alice.store.add(fromAna)
        try await alice.store.add(fromBen)
        alice.join("team", with: [ana])

        let read = try await alice.messenger.markRead(through: fromBen.key)

        #expect(read.map(\.id) == [fromAna.id, fromBen.id])
        #expect(await alice.messenger.receiptItems.map(\.destination) == [ana.destination])
    }

    @Test func aGroupsRowKeepsNoMembers() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let group = Conversation(group: "team", title: "Team")
        try await store.save(group)
        let stored = try await store.storedParticipants(of: group.id)

        // What a group's row kept of its members before they came from its membership is ignored.
        try await store.setStoredParticipants(Identity().publicIdentity.rawRepresentation, of: group.id)

        #expect(stored == Data())
        #expect(try await store.loadConversation(group.id) == group)
    }
}

extension MessageStore {
    /// Writes `data` into the `participants` column of the row of the conversation with `id`, as an earlier version
    /// of this kit did for a group's members.
    fileprivate func setStoredParticipants(_ data: Data, of id: Conversation.ID) throws {
        try database.run(
            "UPDATE conversations SET participants = ?1 WHERE id = ?2",
            [.blob(data), .text(id.description)]
        )
    }
}
