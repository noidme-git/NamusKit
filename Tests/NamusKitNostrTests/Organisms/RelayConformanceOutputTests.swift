import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitWire
import Testing

/// What a ``Relay`` sends its relay, for the conformance check (see `Conformance`): a subscription and its end, a
/// publication, and the responses to a challenge (NIP-42), each as the text that went over the socket.
@Suite(.timeLimit(.minutes(1)))
struct RelayConformanceOutputTests {
    @Test func clientMessages() async throws {
        let alice = try Conformance.key("alice")
        let bob = try Conformance.key("bob")
        let harness = RelayHarness(url: Conformance.relay, credentials: [alice, bob])
        let socket = try await harness.open()
        let filters = [
            Filter(kinds: [.giftWrap], tags: ["p": [alice.publicKey.hexEncodedString()]], since: fixedNow),
            Filter(authors: [alice.publicKey, bob.publicKey], kinds: [.textNote, .reaction], limit: 20)
        ]

        let subscription = try await harness.relay.subscribe(to: filters, id: Conformance.subscriptionID)
        let request = try await socket.nextSentText()
        await harness.relay.unsubscribe(subscription)
        let close = try await socket.nextSentText()

        let event = try UnsignedEvent(author: alice.publicKey, kind: .textNote, content: "Hello", createdAt: fixedNow)
            .signed(with: alice)
        let publishing = Task { await harness.relay.publish(event) }
        let publish = try await socket.nextSentText()
        socket.acknowledge(event)
        #expect(await publishing.value == .accepted(RelayReason("")))

        socket.deliver(.challenge(Conformance.challenge))
        let authentications = try await Self.challengeResponses(on: socket, count: 2)
        #expect(authentications.map(\.signer) == ["alice", "bob"])

        let expectedRequest = ClientMessage.request(subscriptionID: Conformance.subscriptionID, filters: filters)
        #expect(try ClientMessage(parsing: request) == expectedRequest)
        #expect(try ClientMessage(parsing: close) == .close(subscriptionID: Conformance.subscriptionID))
        #expect(try ClientMessage(parsing: publish) == .event(event))

        try Conformance.write(
            ClientMessagesFixture(
                implementation: Conformance.implementation,
                keys: Conformance.keys,
                relay: Conformance.relay.absoluteString,
                now: Conformance.now,
                challenge: Conformance.challenge,
                subscriptionID: Conformance.subscriptionID,
                filters: filters.map { JSONValue.canonicalText($0.json) },
                published: event.jsonText,
                request: request,
                close: close,
                publish: publish,
                authentications: authentications
            ),
            as: "client-messages.json"
        )
    }

    /// The next `count` responses to a challenge the relay sends on `socket`, as they went over it, sorted by their
    /// signers' names.
    static func challengeResponses(
        on socket: ScriptedSocket,
        count: Int
    ) async throws -> [ClientMessagesFixture.Authentication] {
        var responses: [ClientMessagesFixture.Authentication] = []
        for _ in 0..<count {
            let text = try await socket.nextSentText()
            guard case .challengeResponse(let response) = try ClientMessage(parsing: text) else {
                throw UnexpectedMessage(message: .text(text))
            }
            let signer = try #require(Conformance.people.first { $0.value.publicKey == response.author }).key
            responses.append(ClientMessagesFixture.Authentication(signer: signer, text: text))
        }
        return responses.sorted { $0.signer < $1.signer }
    }
}

extension ScriptedSocket {
    /// The next text the relay sends on this socket, as it went over the socket.
    func nextSentText() async throws -> String {
        let message = try await nextSentMessage()
        guard case .text(let text) = message else { throw UnexpectedMessage(message: message) }
        return text
    }
}
