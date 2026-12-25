import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// How the pool reads a retry as a rate limit, its result's ``PublishResult/rateLimit``: a relay's `rate-limited:`
/// answer, or the pause the pool keeps on a relay's writes, at the time left on it, with the waits combined as the
/// plan's verdict combines them; never beside a relay that failed, and never for a relay that rests.
extension PoolHealthTests {
    /// Pauses writes to the second relay for 15 minutes, with a `blocked:` answer, the first relay taking the write.
    func pauseSecondRelay(in harness: Harness, on sockets: [ScriptedSocket]) async throws {
        _ = try await publish(in: harness, on: sockets, answers: ["", "blocked: not here"])
        #expect(await harness.state(of: otherRelayURL).writesPausedUntil == fixedNow.addingTimeInterval(900))
    }

    @Test func aLoneRelayWhoseWritesArePausedIsARateLimitUntilThePauseEnds() async throws {
        let harness = try Harness([relayURL])
        let sockets = try await harness.open()
        let slowed = try await publish(in: harness, on: sockets, answers: ["rate-limited: slow down"])
        #expect(slowed.rateLimit == .answered(retryAfter: nil))

        let paused = try await publish(in: harness, on: sockets, answers: [nil])

        #expect(paused.outcomes.isEmpty)
        #expect(paused.deferred == [relayURL: .writesPaused(wait: .seconds(60))])
        #expect(paused.verdict == .retry(after: nil))
        #expect(paused.rateLimit == .paused(retryAfter: .seconds(60)))
    }

    @Test func aWaitARelayAsksForBesideAPausedRelayIsTheRateLimitWhenAnyOneIsEnough() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        try await pauseSecondRelay(in: harness, on: sockets)

        let answer = "rate-limited: slow down [writes retry=3]"
        let result = try await publish(in: harness, on: sockets, answers: [answer, nil])

        #expect(result.verdict == .retry(after: nil))
        #expect(result.rateLimit == .answered(retryAfter: .seconds(3)))
    }

    @Test func aRelayThatFailsBesideAPausedRelayIsNoRateLimitWhateverWaitItGives() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        try await pauseSecondRelay(in: harness, on: sockets)

        let result = try await publish(in: harness, on: sockets, answers: ["error: busy [load retry=3]", nil])

        #expect(result.verdict == .retry(after: nil))
        #expect(result.rateLimit == nil)
    }

    @Test func aNeededRelayWhoseWritesArePausedHoldsTheWriteBackForThePause() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        _ = try await publish(in: harness, on: sockets, answers: ["rate-limited: slow down", ""])
        let both = PublishPlan(acceptance: .these([relayURL, otherRelayURL]))

        let result = try await publish(under: both, in: harness, on: sockets, answers: [nil, nil])

        #expect(result.outcomes.isEmpty)
        #expect(result.verdict == .retry(after: nil))
        #expect(result.rateLimit == .paused(retryAfter: .seconds(60)))
    }

    @Test func aRelayThatRestsIsNoRateLimit() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        try await restFirstRelay(in: harness, on: sockets)

        let result = try await publish(in: harness, on: sockets, answers: [nil, "invalid: not here"])

        #expect(result.verdict == .retry(after: nil))
        #expect(result.deferred == [relayURL: .resting(wait: .seconds(60))])
        #expect(result.rateLimit == nil)
    }

    @Test func whenEveryRelayIsNeededTheRateLimitIsTheLongestWait() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        let answers = ["rate-limited: slow down [writes retry=3]", "rate-limited: slow down [writes retry=10]"]

        let result = try await publish(under: PublishPlan(acceptance: .all), in: harness, on: sockets, answers: answers)

        #expect(result.verdict == .retry(after: .seconds(10)))
        #expect(result.rateLimit == .answered(retryAfter: .seconds(10)))
    }

    @Test func aWriteAnyRelayTakesIsNoRateLimit() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()

        let result = try await publish(in: harness, on: sockets, answers: ["rate-limited: slow down", ""])

        #expect(result.verdict == .accepted)
        #expect(result.rateLimit == nil)
    }
}
