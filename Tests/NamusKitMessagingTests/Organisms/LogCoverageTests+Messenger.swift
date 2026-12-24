import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

// MARK: - Sending and changing

extension LogCoverageTests {
    @Test func aMessengerLogsWhatItSendsAndChanges() async throws {
        let alice = try await loggedPerson()
        let bob = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: bob)
        _ = try await alice.messenger.conversation(with: bob)
        // Only whether there's a part is written: never its kind or payload.
        let kind = try #require(Message.Part.Kind(rawValue: "zebra.offer"))
        let part = try #require(Message.Part(kind: kind, version: 1, payload: Data("zebra".utf8)))
        let sent = try await alice.messenger.send(Message.Body(text: "zebra hello", part: part), in: chat.id)
        await #expect(throws: MessagingError.emptyMessage) {
            try await alice.messenger.send(Message.Body(text: " "), in: chat.id)
        }
        let elsewhere = Conversation.ID.group("zebra-elsewhere")
        await #expect(throws: MessagingError.conversationNotFound) {
            try await alice.messenger.send(Message.Body(text: "zebra"), in: elsewhere)
        }
        try await alice.messenger.edit(sent.key, text: "zebra edited")
        try await alice.messenger.react(to: sent.key, with: "🦓")
        try await alice.messenger.react(to: sent.key, with: nil)
        await #expect(throws: MessagingError.invalidReaction) {
            try await alice.messenger.react(to: sent.key, with: "")
        }
        try await alice.messenger.resend(sent.key)
        await alice.messenger.apply(.failed(.refused), to: sent.id, for: bob.destination)
        try await alice.messenger.resend(sent.key)
        try await alice.messenger.delete(sent.key)
        await #expect(throws: MessagingError.notEditable) { try await alice.messenger.edit(sent.key, text: "zebra") }

        let category = "messaging"
        let message = token(sent.id)
        expectEntry(.info, category, "Started the conversation with \(token(bob.fingerprint))")
        #expect(sink.entries.filter { $0.message.hasPrefix("Started the conversation") }.count == 1)
        expectEntry(.info, category, """
            Sent \(message) in \(token(chat.id)) to 1 participants, with 0 attachments, a reply false, a part true
            """)
        expectEntry(.warning, category, "Couldn't send a message in \(token(chat.id)): MessagingError.emptyMessage")
        expectEntry(.warning, category, """
            Couldn't send a message in \(token(elsewhere)): MessagingError.conversationNotFound
            """)
        expectEntry(.info, category, "Edited \(message), for everyone in \(token(chat.id)), with a part true")
        expectEntry(.info, category, "Reacted to \(message)")
        expectEntry(.info, category, "Took back the reaction to \(message)")
        expectEntry(.warning, category, "Couldn't react to \(message): MessagingError.invalidReaction")
        expectEntry(.debug, category, "Message \(message) failed to reach no one: nothing to send again")
        expectEntry(.debug, category, """
            Message \(message) to \(token(bob.fingerprint)) is failed (refused): changed true
            """)
        expectEntry(.info, category, "Sending \(message) again to the 1 participants it failed to reach")
        expectEntry(.info, category, "Deleted \(message) for everyone in \(token(chat.id))")
        expectEntry(.warning, category, "Couldn't edit \(message): MessagingError.notEditable")
        expectNothingPersonal()
    }

    @Test func aMessengerLogsWhatItRemoves() async throws {
        let alice = try await loggedPerson()
        let bob = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: bob)
        let sent = try await alice.messenger.send(Message.Body(text: "zebra hello"), in: chat.id)
        try await alice.messenger.removeMessage(sent.key)
        try await alice.messenger.removeMessage(sent.key)
        try await alice.messenger.removeMessages(before: at(10))
        try await alice.messenger.removeConversation(chat.id)

        let category = "messaging"
        let message = token(sent.id)
        expectEntry(.debug, category, "Took message \(message) out of the outbox for 1 participants")
        expectEntry(.info, category, "Removed message \(message) from this device, and 0 changes held for it")
        expectEntry(.debug, category, "Held no message \(message): nothing removed")
        expectEntry(.info, category, "Removed 0 messages by retention, taking 0 out of the outbox")
        expectEntry(.info, category, "Removed conversation \(token(chat.id)), taking 0 messages out of the outbox")
        expectNothingPersonal()
    }

    @Test func aMessengerLogsWhatItCouldNotRemoveOrAcceptWhenTheHistoryFails() async throws {
        let alice = try await loggedPerson()
        let bob = Identity().publicIdentity
        let chat = try await alice.messenger.conversation(with: bob)
        let sent = try await alice.messenger.send(Message.Body(text: "zebra hello"), in: chat.id)
        let request = Conversation(with: Identity().publicIdentity, isRequest: true)
        try await alice.store.save(request)
        try await alice.store.dropMessagesTable()

        await #expect(throws: MessagingError.self) { try await alice.messenger.removeMessage(sent.key) }
        await #expect(throws: MessagingError.self) {
            try await alice.messenger.removeMessages(before: at(10), in: chat.id)
        }
        await #expect(throws: MessagingError.self) { try await alice.messenger.removeConversation(chat.id) }
        await #expect(throws: MessagingError.self) { try await alice.messenger.acceptRequest(request.id) }

        let category = "messaging"
        let failure = "MessagingError.storageFailed"
        expectEntry(.error, category, "Couldn't remove message \(token(sent.id)): \(failure)")
        expectEntry(.error, category, "Couldn't remove messages by retention: \(failure)")
        expectEntry(.error, category, "Couldn't remove conversation \(token(chat.id)): \(failure)")
        expectEntry(.error, category, "Couldn't accept the request in \(token(request.id)): \(failure)")
        expectNothingPersonal()
    }

    @Test func aMessengerLogsItsRunningItsSettingAndTheOutboxUpdatesItFollows() async throws {
        let alice = try await loggedPerson(isSending: true)
        let sender = Identity()
        await alice.messenger.start()
        await alice.messenger.start()
        await alice.messenger.setReceiptPolicy(ReceiptPolicy(sendsReadReceipts: false))
        await alice.messenger.setReceiptPolicy(ReceiptPolicy(sendsReadReceipts: false))
        await alice.messenger.stop()
        await alice.messenger.stop()

        // A receipt the messenger sends, and the outbox's updates for it, which the test hands over itself.
        _ = try await alice.messenger.receive(Event.message("zebra").sealed(from: sender, to: alice.publicIdentity))
        var items = alice.sent.makeAsyncIterator()
        let receipt = try await items.expectNext()
        await alice.messenger.apply(Outbox.Update(id: receipt.id, destination: receipt.destination, state: .accepted))
        _ = try await alice.messenger.receive(Event.message("zebra").sealed(from: sender, to: alice.publicIdentity))
        let failing = try await items.expectNext()
        let failure = Outbox.Update(id: failing.id, destination: failing.destination, state: .failed(.expired))
        await alice.messenger.apply(failure)
        await alice.messenger.apply(Outbox.Update(id: "zebra-item", destination: "zebra", state: .accepted))

        let category = "messaging"
        let destination = token(sender.fingerprint.hexEncodedString())
        expectEntry(.info, category, "Started following the outbox, and the groups' members true")
        expectEntry(.debug, category, "Handed the outbox 0 queued messages again")
        expectEntry(.debug, category, "Following the outbox already: the start does nothing")
        expectEntry(.notice, category, "The receipt policy changed: sends read receipts false, reciprocal true")
        #expect(sink.entries.filter { $0.level == .notice }.count == 1)
        expectEntry(.info, category, "Stopped following the outbox and the groups' members")
        expectEntry(.debug, category, "Not following the outbox: the stop does nothing")
        expectEntry(.debug, category, "Sent a delivered receipt for 1 messages to \(token(sender.fingerprint))")
        expectEntry(.debug, category, """
            A transport took receipt \(token(receipt.id)) to \(destination): it leaves the outbox
            """)
        expectEntry(.warning, category, "Receipt \(token(failing.id)) to \(destination) failed (expired)")
        expectEntry(.debug, category, "An outbox update for \(token("zebra-item")) that isn't this messenger's")
        expectNothingPersonal()
    }
}

// MARK: - Receiving

extension LogCoverageTests {
    @Test func aMessengerLogsWhatArrivesAndWhatItMakesOfIt() async throws {
        let bob = try await loggedPerson()
        let alice = Identity()
        func sealed(_ event: Event) throws -> Data {
            try event.sealed(from: alice, to: bob.publicIdentity)
        }
        let first = Event.message("zebra hi")
        let later = Message.ID()
        let edit = Event.change(.edit(later, text: "zebra edited"))
        _ = try await bob.messenger.receive(sealed(first))
        _ = try await bob.messenger.receive(sealed(first))
        _ = try await bob.messenger.receive(sealed(edit))
        _ = try await bob.messenger.receive(sealed(.message("zebra later", id: later.rawValue)))
        _ = try await bob.messenger.receive(sealed(.change(.reaction(later, emoji: "🦓"))))
        await #expect(throws: (any Error).self) { try await bob.messenger.receive(Data("zebra".utf8)) }
        let own = try await bob.messenger.send(Message.Body(text: "zebra mine"), in: .direct(alice.fingerprint))
        let foreignEdit = Event.change(.edit(own.id, text: "zebra"))
        await #expect(throws: MessagingError.notEditable) { try await bob.messenger.receive(sealed(foreignEdit)) }
        let read = Event.receipt(.read, for: [own.id])
        _ = try await bob.messenger.receive(sealed(read))
        await bob.messenger.setReceiptPolicy(ReceiptPolicy(sendsReadReceipts: false))
        _ = try await bob.messenger.receive(sealed(.receipt(.read, for: [own.id])))
        try await bob.messenger.markRead(through: later.key(in: .direct(alice.fingerprint), by: alice.fingerprint))

        let category = "messaging"
        let person = token(alice.fingerprint)
        let firstID = token(first.id)
        expectEntry(.info, category, "\(person) started a conversation, as a request false")
        expectEntry(.debug, category, "Received message \(firstID) from \(person): a new message")
        expectEntry(.debug, category, "\(firstID) from \(person) came before: answered again")
        expectEntry(.debug, category, "Received message \(firstID) from \(person): a copy")
        expectEntry(.debug, category, "Holding the edit of \(token(later)) until it arrives, from \(person)")
        expectEntry(.debug, category, "Applied the 1 changes held for \(token(later))")
        expectEntry(.debug, category, "The reaction of \(token(later)) from \(person) changed it: true")
        expectEntry(.warning, category, "Turned down 5 bytes that arrived")
        expectEntry(.debug, category, "\(person) didn't write \(token(own.id)), so can't change it")
        expectEntry(.warning, category, "Couldn't take in \(token(foreignEdit.id)): MessagingError.notEditable")
        #expect(sink.entries.filter { $0.level >= .warning && $0.message.hasSuffix("notEditable") }.count == 1)
        expectEntry(.debug, category, "A read receipt from \(person) for 1 messages moved 1 on")
        expectEntry(.debug, category, "A read receipt counts as delivered: this device sends none")
        expectEntry(.info, category, "Marked 2 messages of \(token(Conversation.ID.direct(alice.fingerprint))) read")
        expectEntry(.debug, category, "Read receipts are off: none sent")
        expectNothingPersonal()
    }

    @Test func aMessengerLogsWhatTheStoreKeepsOutAndWhy() async throws {
        let bob = try await loggedPerson()
        let alice = Identity()
        let tooOld = Event.message("zebra", date: startDate.addingTimeInterval(-MessageStore.removalMemory - 1))
        _ = try await bob.messenger.receive(tooOld.sealed(from: alice, to: bob.publicIdentity))
        // A message removed here, which a copy brings again, and its author's edit of it.
        let chat = Conversation(with: alice.publicIdentity)
        try await bob.store.save(chat)
        let removed = storedMessage("zebra", in: chat.id, author: alice.fingerprint)
        try await bob.store.add(removed)
        try await bob.store.removeMessage(removed.key)
        let copy = Event.message("zebra", id: removed.id.rawValue, date: startDate)
        _ = try await bob.messenger.receive(copy.sealed(from: alice, to: bob.publicIdentity))
        let edit = Event.change(.edit(removed.id, text: "zebra"), date: startDate)
        _ = try await bob.messenger.receive(edit.sealed(from: alice, to: bob.publicIdentity))
        // A retention cutoff an app set later than now keeps out what arrives before it.
        try await bob.store.removeMessages(before: startDate.addingTimeInterval(60))
        let early = Event.message("zebra", date: startDate)
        _ = try await bob.messenger.receive(early.sealed(from: alice, to: bob.publicIdentity))

        let category = "messaging"
        let person = token(alice.fingerprint)
        expectEntry(.warning, category, """
            Turned down \(token(tooOld.id)) from \(person), unanswered: sent too long ago to tell from a copy of a \
            message removed here
            """)
        expectEntry(.debug, category, "Message \(token(removed.id)) was removed here or is past retention")
        expectEntry(.debug, category, """
            The edit of \(token(removed.id)) from \(person) is for a message kept out here: answered, and dropped
            """)
        expectEntry(.info, category, """
            Turned down \(token(early.id)): arrived before its conversation's retention cutoff
            """)
        expectNothingPersonal()
    }

    @Test func aMessengerLogsAHeldChangeThatCanNotApplyOnceItsMessageArrives() async throws {
        let bob = try await loggedPerson()
        let alice = Identity()
        let carol = Identity()
        let team = "zebra-team"
        bob.join(team, with: [alice.publicIdentity, carol.publicIdentity])
        let later = Message.ID()
        // Carol edits Alice's message before it arrives: it's held, then turned down once the message shows who wrote
        // it, without costing the message itself.
        let foreignEdit = Event.change(.edit(later, text: "zebra edited"), group: team)
        _ = try await bob.messenger.receive(foreignEdit.sealed(from: carol, to: bob.publicIdentity))
        let message = Event.message("zebra later", id: later.rawValue, group: team)
        let arrival = try await bob.messenger.receive(message.sealed(from: alice, to: bob.publicIdentity))

        guard case .message(let stored) = arrival else {
            Issue.record("Not a new message: \(arrival)")
            return
        }
        #expect(stored.editDate == nil)
        let category = "messaging"
        let person = token(carol.fingerprint)
        expectEntry(.debug, category, "Holding the edit of \(token(later)) until it arrives, from \(person)")
        expectEntry(.debug, category, "\(person) didn't write \(token(later)), so can't change it")
        expectEntry(.warning, category, """
            Dropped the edit held for \(token(later)) from \(person): MessagingError.notEditable
            """)
        expectNothingPersonal()
    }

    @Test func aMessengerLogsTheSenderPolicyAndTheRequestsItHolds() async throws {
        let stranger = Identity()
        let refused = Identity()
        let bob = try await loggedPerson { sender in
            sender == refused.publicIdentity ? .refuse : .holdAsRequest
        }
        let fromStranger = Event.message("zebra hello")
        _ = try await bob.messenger.receive(fromStranger.sealed(from: stranger, to: bob.publicIdentity))
        let fromRefused = Event.message("zebra spam")
        _ = try await bob.messenger.receive(fromRefused.sealed(from: refused, to: bob.publicIdentity))
        let request = Conversation.ID.direct(stranger.fingerprint)
        try await bob.messenger.acceptRequest(request)
        try await bob.messenger.acceptRequest(request)
        let missing = Conversation.ID.direct(refused.fingerprint)
        await #expect(throws: MessagingError.conversationNotFound) { try await bob.messenger.acceptRequest(missing) }

        let category = "messaging"
        expectEntry(.info, category, "\(token(stranger.fingerprint)) started a conversation, as a request true")
        expectEntry(.debug, category, "Not answering \(token(fromStranger.id)): the conversation is a request")
        expectEntry(.info, category, """
            Refused \(token(fromRefused.id)) from \(token(refused.fingerprint)), as the sender policy says
            """)
        expectEntry(.info, category, """
            Accepted the request in \(token(request)), 1 conversations with its person in all: answering 1 messages
            """)
        expectEntry(.debug, category, """
            No conversation with the person of \(token(request)) is a request: nothing to accept
            """)
        expectEntry(.warning, category, """
            Couldn't accept the request in \(token(missing)): MessagingError.conversationNotFound
            """)
        expectNothingPersonal()
    }

    @Test func aMessengerLogsWhatItHoldsForAGroupAndWhatItForgets() async throws {
        let bob = try await loggedPerson(followsOutbox: true)
        let alice = Identity()
        let team = "zebra-team"
        let held = Event.message("zebra to all", group: team)
        _ = try await bob.messenger.receive(held.sealed(from: alice, to: bob.publicIdentity))
        bob.join(team, with: [alice.publicIdentity])
        let changed = "Group \(token(team)) changed: cancelled 0 items to former members, released 1 held events"
        await sink.waitForEntry { $0.message == changed }
        // One more event waiting for a group than the messenger keeps: the oldest is forgotten. A group's events wait
        // unanswered, so nothing else piles up meanwhile.
        for _ in 0...1_000 {
            let waiting = Event.message("zebra", group: "zebra-waiting")
            _ = try await bob.messenger.receive(waiting.sealed(from: alice, to: bob.publicIdentity))
        }

        let category = "messaging"
        expectEntry(.debug, category, """
            Holding \(token(held.id)) from \(token(alice.fingerprint)) until group \(token(team)) admits them
            """)
        expectEntry(.debug, category, "Taking in 1 events held for group \(token(team))")
        expectEntry(.info, category, "Started the conversation of group \(token(team))")
        expectEntry(.info, category, changed)
        expectEntry(.warning, category, "Forgot the 1 oldest events held, to keep within the limits on what's held")
        expectNothingPersonal()
    }

    @Test func aMessengerLogsWhatItTurnsDownForTheGroupsItHasNoPartIn() async throws {
        let bob = try await loggedPerson(isSending: true)
        let alice = Identity()
        let team = "zebra-team"
        bob.join(team, with: [alice.publicIdentity])
        let sent = try await bob.messenger.send(Message.Body(text: "zebra hi"), in: .group(team))
        let unread = storedMessage("zebra", in: .group(team), author: alice.fingerprint, sentAt: 1)
        try await bob.store.add(unread)
        // Bob is taken out: what Alice sends now is turned down, and nothing Bob sent goes again.
        bob.groups.set([alice.publicIdentity], of: team)
        let left = Event.message("zebra after you left", group: team)
        _ = try await bob.messenger.receive(left.sealed(from: alice, to: bob.publicIdentity))
        await #expect(throws: MessagingError.notAMember) { try await bob.messenger.resend(sent.key) }
        try await bob.messenger.markRead(through: unread.key)
        await bob.messenger.start()
        let noGroups = try await loggedPerson(takesPartInGroups: false)
        _ = try await noGroups.messenger.receive(left.sealed(from: alice, to: noGroups.publicIdentity))

        let category = "messaging"
        let group = token(Conversation.ID.group(team))
        let person = token(alice.fingerprint)
        expectEntry(.info, category, "Turned down a group event from \(person): not a member here")
        expectEntry(.warning, category, "Couldn't send again \(token(sent.id)): MessagingError.notAMember")
        expectEntry(.warning, category, "No read receipts for \(group): MessagingError.notAMember")
        expectEntry(.warning, category, """
            Left the messages of \(group) that haven't reached everyone as they are: MessagingError.notAMember
            """)
        expectEntry(.info, category, """
            Turned down a group event from \(person): this messenger takes part in no group
            """)
        expectNothingPersonal()
    }

    @Test func aMessengerLogsGroupsItCanNotRead() async throws {
        let identity = Identity()
        let store = try MessageStore(location: .inMemory, now: now.closure, log: log)
        let outbox = Outbox(transports: [UnreachableTransport()], store: InMemoryFileStore(), now: now.closure)
        let messenger = Messenger(
            identity: identity,
            store: store,
            outbox: outbox,
            groups: UnreadableGroupMembership(),
            now: now.closure,
            log: log
        )
        await messenger.start()
        let team = Conversation.ID.group("zebra-team")
        await #expect(throws: UnreadableGroupMembership.Unreadable.self) {
            try await messenger.send(Message.Body(text: "zebra"), in: team)
        }

        let category = "messaging"
        expectEntry(.error, category, "Couldn't follow the groups' members: UnreadableGroupMembership.Unreadable")
        expectEntry(.info, category, "Started following the outbox, and the groups' members false")
        expectEntry(.error, category, "Couldn't send a message in \(token(team)): UnreadableGroupMembership.Unreadable")
        expectNothingPersonal()
    }
}
