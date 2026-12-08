import Foundation
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxBudgetTests {
    @Test func theBurstGoesAtOnceThenItemsGoAtTheSteadyRate() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], budget: Outbox.Budget(burst: 2, perSecond: 1), clock: clock)
        try await outbox.start()

        for destination in ["a", "b", "c", "d"] {
            await outbox.add(item(destination, to: destination))
        }
        await outbox.settle()
        // The two sends of the burst run side by side, in either order.
        #expect(Set(server.sentIDs) == ["a", "b"])

        clock.advance(by: .milliseconds(999))
        await outbox.settle()
        #expect(server.sentIDs.count == 2)

        clock.advance(by: .milliseconds(1))
        await outbox.settle()
        #expect(server.sentIDs.count == 3)
        #expect(server.sentIDs.last == "c")

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs.count == 4)
        #expect(server.sentIDs.last == "d")
    }

    @Test func theMostUrgentItemTakesTheNextSend() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], budget: Outbox.Budget(burst: 1, perSecond: 1), clock: clock)
        try await outbox.start()

        await outbox.add(item("backlog-1", to: "a", priority: .low))
        await outbox.add(item("backlog-2", to: "b", priority: .low))
        await outbox.add(item("receipt", to: "c"))
        await outbox.add(item("message", to: "d", priority: .high))
        await outbox.settle()
        #expect(server.sentIDs == ["backlog-1"])

        for _ in 0..<3 {
            clock.advance(by: .seconds(1))
            await outbox.settle()
        }

        #expect(server.sentIDs == ["backlog-1", "message", "receipt", "backlog-2"])
    }

    @Test func aReserveKeepsSendsForMoreUrgentItems() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        let budget = Outbox.Budget(burst: 3, perSecond: 1, reserves: [.low: 2])
        let outbox = makeOutbox([server], budget: budget, clock: clock)
        try await outbox.start()

        await outbox.add(item("backlog-1", to: "a", priority: .low))
        await outbox.add(item("backlog-2", to: "b", priority: .low))
        await outbox.settle()
        #expect(server.sentIDs == ["backlog-1"])

        await outbox.add(item("message", to: "c", priority: .high))
        await outbox.settle()
        #expect(server.sentIDs == ["backlog-1", "message"])

        // The low item waits until the budget is back above its reserve: two more sends, two seconds.
        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs.count == 2)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["backlog-1", "message", "backlog-2"])
    }

    @Test func aRateLimitEmptiesTheBudget() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.rateLimited(retryAfter: .seconds(1))])
        let outbox = makeOutbox([server], budget: Outbox.Budget(burst: 5, perSecond: 1), clock: clock)
        try await outbox.start()

        await outbox.add(item("1", to: "a"))
        await outbox.settle()
        await outbox.add(item("2", to: "b"))
        await outbox.settle()
        // Four sends were left, but the rate limit emptied the budget.
        #expect(server.sentIDs == ["1"])

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1", "2"])
    }

    @Test func aTryThatFindsNoTransportGivesItsSendBack() async throws {
        let server = FakeTransport()
        server.makeUnreachable("a")
        let outbox = makeOutbox([server], budget: Outbox.Budget(burst: 1, perSecond: 0.001))
        try await outbox.start()

        await outbox.add(item("1", to: "a"))
        await outbox.add(item("2", to: "b"))
        await outbox.settle()

        #expect(server.sentIDs == ["2"])
    }

    @Test func aBudgetKeepsItsShape() {
        let budget = Outbox.Budget(burst: 4, perSecond: 2, reserves: [.normal: 1, .low: 9, .high: 3])

        #expect(budget.reserve(for: .high) == 0)
        #expect(budget.reserve(for: .normal) == 1)
        // A reserve as large as the burst counts as one less, so low items can still go.
        #expect(budget.reserve(for: .low) == 3)
    }
}
