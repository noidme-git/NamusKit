import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Message keys

extension MessengerSafetyTests {
    /// Gives Bob Mallory's message to him alone that reuses an ID of Alice's, then Alice's message with that ID in the
    /// group, and returns the keys of both.
    private func receiveDecoyAndReal(_ bob: Person) async throws -> (decoy: Message.Key, real: Message.Key) {
        joinTeam(bob)
        let id = Message.ID()
        // Mallory saw Alice's ID in the group and gets a direct message with it to Bob first.
        try await bob.messenger.receive(sealed(.message("Decoy", id: id.rawValue), from: mallory, to: bob))
        try await bob.messenger.receive(sealed(.message("Real", id: id.rawValue, group: "team"), to: bob))
        let decoy = id.key(in: .direct(mallory.fingerprint), by: mallory.fingerprint)
        return (decoy, id.key(in: .group("team"), by: alice.fingerprint))
    }

    @Test func reactionByKeyReachesTheGroupMessage() async throws {
        let bob = try await makeBob()
        let (decoy, real) = try await receiveDecoyAndReal(bob)

        let reacted = try await bob.messenger.react(to: real, with: "👍")

        #expect(reacted.key == real)
        #expect(try await bob.store.loadMessage(real)?.reactions.map(\.emoji) == ["👍"])
        #expect(try await bob.store.loadMessage(decoy)?.reactions.isEmpty == true)
    }

    @Test func removalByKeyLeavesTheDecoy() async throws {
        let bob = try await makeBob()
        let (decoy, real) = try await receiveDecoyAndReal(bob)

        try await bob.messenger.removeMessage(real)

        #expect(try await bob.store.loadMessage(real) == nil)
        #expect(try await bob.store.loadMessage(decoy)?.body.text == "Decoy")
    }
}
