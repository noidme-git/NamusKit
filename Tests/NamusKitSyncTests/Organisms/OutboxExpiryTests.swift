import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

/// Items that aren't delivered in time fail as expired, accepted or not.
@Suite(.timeLimit(.minutes(1)))
struct OutboxExpiryTests {
    @Test func anItemThatIsNeverAcceptedExpires() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(7 * 86_400 - 1))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .queued)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(await updates.next(2) == [update("1", .queued), update("1", .failed(.expired))])
    }

    @Test func anAcceptedItemExpiresUndelivered() async throws {
        let clock = ManualClock()
        let outbox = makeOutbox([FakeTransport()], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(7 * 86_400))
        await outbox.settle()

        #expect(await outbox.state(of: "1", to: "ana") == .failed(.expired))
    }

    @Test func anItemExpiresByItsOwnExpirationDate() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1", expirationDate: testStartDate.addingTimeInterval(60)))
        await outbox.settle()

        clock.advance(by: .seconds(59))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .queued)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .failed(.expired))
    }

    @Test func anItemAddedPastItsExpirationDateFailsWithoutBeingSent() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(item("1", expirationDate: testStartDate.addingTimeInterval(-1)))
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await outbox.state(of: "1", to: "ana") == .failed(.expired))
    }
}
