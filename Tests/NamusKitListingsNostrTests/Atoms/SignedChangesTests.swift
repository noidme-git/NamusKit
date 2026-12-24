import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import Testing

/// The events signed for the latest changes: kept by key, the oldest forgotten past the capacity.
struct SignedChangesTests {
    static func event(_ text: String) throws -> Event {
        try UnsignedEvent(author: Samples.seller.publicKey, kind: 1, content: text, createdAt: Samples.now)
            .signed(with: Samples.seller)
    }

    @Test func theOldestChangeIsForgottenPastTheCapacity() throws {
        var changes = SignedChanges(capacity: 2)
        let first = try Self.event("first")
        let second = try Self.event("second")
        let third = try Self.event("third")

        changes.remember(first, for: .sample("one"))
        changes.remember(second, for: .sample("two"))
        changes.remember(second, for: .sample("two"))
        changes.remember(third, for: .sample("three"))

        #expect(changes[.sample("one")] == nil)
        #expect(changes[.sample("two")] == second)
        #expect(changes[.sample("three")] == third)
    }

    @Test func aForgottenChangeHasNoEvent() throws {
        var changes = SignedChanges(capacity: 2)
        changes.remember(try Self.event("first"), for: .sample("one"))

        changes.forget(.sample("one"))
        changes.forget(.sample("never"))

        #expect(changes[.sample("one")] == nil)
    }
}
