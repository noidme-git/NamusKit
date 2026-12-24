import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// What the stand-in relay does with a search (NIP-50): nothing, as a pool's relay that doesn't list NIP-50, so code
/// tested on it meets what a pool gives where no relay searches.
extension InMemoryRelayTests {
    @Test func itDoesntSearchAsAPoolsRelayThatDoesntListNIP50() async throws {
        let lamp = try event("a lamp for sale")
        let like = try event("+", kind: .reaction, after: 1)
        _ = await publish(lamp)
        _ = await publish(like)
        let service: any RelayService = relay
        let search = Filter(kinds: [.textNote], search: "lamp")

        let searching = try await service.subscribe(to: [search], on: nil, id: "search", resume: nil)
        var received: [SubscriptionUpdate] = []
        for await update in searching {
            received.append(update)
        }
        #expect(received == [.endOfStoredEvents])
        #expect(try await storedUpdates([search, Filter(kinds: [.reaction])]) == [
            .event(like, relay: relayURL), .endOfStoredEvents
        ])
        await #expect(throws: NostrError.noRelayAnswered) {
            try await service.fetch([search], on: nil, pageSize: 10, after: nil)
        }
    }
}
