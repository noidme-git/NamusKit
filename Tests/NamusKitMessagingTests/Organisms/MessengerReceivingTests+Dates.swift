import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Dates

extension MessengerReceivingTests {
    @Test func slowSenderClockFiledAfterLatest() async throws {
        let bob = try await makeBob()
        let chat = try await bob.messenger.conversation(with: alice.publicIdentity)
        let question = try await bob.messenger.send(Message.Body(text: "Lunch at one?"), in: chat.id)
        now.advance(by: 60)
        // Alice's clock is three minutes behind Bob's.
        let stamped = at(1_000 - 180)

        let arrival = try await bob.messenger.receive(sealed(.message("Yes", date: stamped), to: bob))

        guard case .message(let reply) = arrival else {
            Issue.record("Expected the reply, got \(arrival)")
            return
        }
        #expect(reply.sentDate == stamped)
        #expect(reply.historyDate == question.historyDate)
        #expect(reply.receivedDate == at(1_060))
        let history = try await bob.store.loadMessages(in: chat.id, limit: 10)
        #expect(history.map(\.body.text) == ["Lunch at one?", "Yes"])
        #expect(history.last?.sentDate == stamped)
    }

    @Test func futureTimeCappedAtArrival() async throws {
        let bob = try await makeBob()
        // Alice's clock is an hour ahead of Bob's.
        let event = Event.message("Hi", date: at(1_000 + 3_600))

        let arrival = try await bob.messenger.receive(sealed(event, to: bob))

        guard case .message(let message) = arrival else {
            Issue.record("Expected a message, got \(arrival)")
            return
        }
        #expect(message.sentDate == at(1_000))
        #expect(message.historyDate == at(1_000))
        #expect(message.receivedDate == at(1_000))
    }

    @Test func summariesOrderByHistory() async throws {
        let bob = try await makeBob()
        let carol = Identity()
        let chat = try await bob.messenger.conversation(with: alice.publicIdentity)
        try await bob.messenger.send(Message.Body(text: "Lunch at one?"), in: chat.id)
        now.advance(by: 30)
        // Carol wrote as Bob asked; her message comes half a minute later.
        try await bob.messenger.receive(sealed(.message("Running late", date: at(1_000)), from: carol, to: bob))
        now.advance(by: 30)
        // Alice's reply, from a clock three minutes behind, comes last, and is filed with Bob's question.
        try await bob.messenger.receive(sealed(.message("Yes", date: at(820)), to: bob))

        let summaries = try await bob.store.loadSummaries()

        #expect(summaries.map(\.id) == [chat.id, .direct(carol.fingerprint)])
        #expect(summaries.first?.lastMessage?.body.text == "Yes")
    }
}
