import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// A relay's health on a manual clock: the rests that follow failures, doubling, and the success that ends them.
@Suite(.timeLimit(.minutes(1)))
struct RelayHealthTests {
    let clock = ManualClock()

    /// Health on the test's clock, its dates from the clock's.
    func health(exempt: Set<URL> = [], policy: RelayHealthPolicy = RelayHealthPolicy()) -> RelayHealth {
        RelayHealth(policy: policy, exempt: exempt, clock: clock, now: { [clock] in clock.date })
    }

    /// The date `seconds` from the clock's date now.
    func inSeconds(_ seconds: Int) -> Date {
        clock.date.addingTimeInterval(TimeInterval(seconds))
    }

    /// Records `count` failures of `relay`.
    func fail(_ relay: URL, times count: Int, in health: RelayHealth) async {
        for _ in 0..<count {
            await health.record(.failure, from: relay)
        }
    }

    // MARK: Rest

    @Test func aRelayIsHealthyUntilItFailsThreeTimesInARow() async {
        let health = health()
        #expect(await health.state(of: relayURL).isHealthy)

        await fail(relayURL, times: 2, in: health)
        #expect(await health.state(of: relayURL).isHealthy)

        await fail(relayURL, times: 1, in: health)
        let state = await health.state(of: relayURL)
        #expect(state.restingUntil == inSeconds(60))
        #expect(state.writesPausedUntil == nil)
    }

    @Test func eachRestAfterTheFirstFollowsOneFailureAndDoublesUpToAnHour() async throws {
        let health = health()
        await fail(relayURL, times: 3, in: health)
        var rests: [Int] = []
        for _ in 0..<8 {
            let until = try #require(await health.state(of: relayURL).restingUntil)
            let rest = Int(until.timeIntervalSince(clock.date))
            rests.append(rest)
            clock.advance(by: .seconds(rest))
            #expect(await health.state(of: relayURL).isHealthy)
            await fail(relayURL, times: 1, in: health)
        }
        #expect(rests == [60, 120, 240, 480, 960, 1_920, 3_600, 3_600])
    }

    @Test func aFailureWhileARelayRestsDoesntStretchItsRest() async {
        let health = health()
        await fail(relayURL, times: 3, in: health)
        clock.advance(by: .seconds(30))

        await fail(relayURL, times: 2, in: health)

        #expect(await health.state(of: relayURL).restingUntil == inSeconds(30))
        clock.advance(by: .seconds(30))
        await fail(relayURL, times: 1, in: health)
        #expect(await health.state(of: relayURL).restingUntil == inSeconds(120))
    }

    @Test func aSuccessEndsARestAndStartsTheLadderOver() async {
        let health = health()
        await fail(relayURL, times: 3, in: health)
        clock.advance(by: .seconds(60))
        await fail(relayURL, times: 1, in: health)

        await health.record(.success, from: relayURL)

        #expect(await health.state(of: relayURL).isHealthy)
        await fail(relayURL, times: 2, in: health)
        #expect(await health.state(of: relayURL).isHealthy)
        await fail(relayURL, times: 1, in: health)
        #expect(await health.state(of: relayURL).restingUntil == inSeconds(60))
    }

    @Test func aConnectionThatOpensIsASuccessAndOneThatFailsAFailure() async {
        let health = health()
        for _ in 0..<3 {
            await health.recordConnection(.failed, at: relayURL)
        }
        #expect(await health.state(of: relayURL).restingUntil == inSeconds(60))

        await health.recordConnection(.opened(latency: .milliseconds(200)), at: relayURL)

        #expect(await health.state(of: relayURL).isHealthy)
    }

    @Test func anAnswerBreaksARowOfFailures() async {
        let health = health()
        await fail(relayURL, times: 2, in: health)
        await health.record(.answered, from: relayURL)
        await fail(relayURL, times: 2, in: health)
        #expect(await health.state(of: relayURL).isHealthy)
    }

    @Test func aRelayThatAnswersButNotAsARelayRestsSixHours() async {
        let health = health()
        await health.recordConnection(.brokenAnswer, at: relayURL)
        #expect(await health.state(of: relayURL).restingUntil == inSeconds(21_600))
    }

    @Test func eachRelayHasItsOwnHealth() async {
        let health = health()
        await fail(relayURL, times: 3, in: health)
        #expect(await health.state(of: otherRelayURL).isHealthy)
    }
}
