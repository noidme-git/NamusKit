import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A relay's health on a manual clock: the rests that follow failures and the write pauses that follow refusals, each
/// doubling, the success that ends them, and the exempt relays that have neither.
@Suite(.timeLimit(.minutes(1)))
struct RelayHealthTests {
    let clock = ManualClock()

    /// Health on the test's clock, its dates from the clock's.
    func health(exempt: Set<URL> = [], policy: RelayHealthPolicy = RelayHealthPolicy()) -> RelayHealth {
        var policy = policy
        policy.exempt = exempt
        return RelayHealth(policy: policy, clock: clock, now: { [clock] in clock.date })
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

    // MARK: Write pauses

    @Test func aFinalRefusalPausesWritesFifteenMinutesDoublingUpToSixHours() async throws {
        let health = health()
        var pauses: [Int] = []
        for _ in 0..<7 {
            await health.record(.refusal(.blocked), from: relayURL)
            let state = await health.state(of: relayURL)
            #expect(state.restingUntil == nil)
            let until = try #require(state.writesPausedUntil)
            let pause = Int(until.timeIntervalSince(clock.date))
            pauses.append(pause)
            clock.advance(by: .seconds(pause))
        }
        #expect(pauses == [900, 1_800, 3_600, 7_200, 14_400, 21_600, 21_600])
    }

    @Test func aRateLimitPausesWritesAMinuteDoubling() async {
        let health = health()
        await health.record(.refusal(.rateLimited), from: relayURL)
        #expect(await health.state(of: relayURL).writesPausedUntil == inSeconds(60))
        clock.advance(by: .seconds(60))
        await health.record(.refusal(.rateLimited), from: relayURL)
        #expect(await health.state(of: relayURL).writesPausedUntil == inSeconds(120))
    }

    @Test func aRefusalWithACodeThePolicyDoesntPauseForPausesNothing() async {
        let health = health()
        for code in [RelayReason.Code.invalid, .unsupported, .muted, .duplicate] {
            await health.record(.refusal(code), from: relayURL)
        }
        #expect(await health.state(of: relayURL).isHealthy)
    }

    @Test func aRefusalWhileWritesArePausedDoesntStretchThePause() async {
        let health = health()
        await health.record(.refusal(.blocked), from: relayURL)
        clock.advance(by: .seconds(60))
        await health.record(.refusal(.rateLimited), from: relayURL)
        #expect(await health.state(of: relayURL).writesPausedUntil == inSeconds(840))
    }

    @Test func aWriteAcceptedOutsideAPauseStartsThePausesOver() async {
        let health = health()
        await health.record(.refusal(.blocked), from: relayURL)
        await health.record(.success, from: relayURL)
        #expect(await health.state(of: relayURL).writesPausedUntil == inSeconds(900))

        clock.advance(by: .seconds(900))
        await health.record(.success, from: relayURL)
        await health.record(.refusal(.blocked), from: relayURL)
        #expect(await health.state(of: relayURL).writesPausedUntil == inSeconds(900))
    }

    @Test func aConnectionThatOpensLeavesAPauseOn() async {
        let health = health()
        await health.record(.refusal(.restricted), from: relayURL)
        await health.recordConnection(.opened(latency: .milliseconds(80)), at: relayURL)
        #expect(await health.state(of: relayURL).writesPausedUntil == inSeconds(900))
    }

    // MARK: Exempt relays

    @Test func anExemptRelayNeverRestsAndNeverHasItsWritesPaused() async {
        let health = health(exempt: [relayURL])
        await fail(relayURL, times: 10, in: health)
        await health.recordConnection(.brokenAnswer, at: relayURL)
        await health.record(.refusal(.blocked), from: relayURL)
        await health.record(.refusal(.rateLimited), from: relayURL)
        #expect(await health.state(of: relayURL).isHealthy)
    }

    @Test func aRelayMadeExemptStopsRestingAndHasItsWritesResumed() async {
        let health = health()
        await fail(relayURL, times: 3, in: health)
        await health.record(.refusal(.blocked), from: relayURL)
        await fail(otherRelayURL, times: 3, in: health)

        await health.setExempt([relayURL])

        #expect(await health.state(of: relayURL).isHealthy)
        #expect(await health.state(of: otherRelayURL).restingUntil == inSeconds(60))
        await fail(relayURL, times: 3, in: health)
        #expect(await health.state(of: relayURL).isHealthy)
    }

    // MARK: Ranking

    /// Relays at `names`, as `wss://<name>.example`.
    func relays(_ names: String...) -> [URL] {
        names.map { URL(string: "wss://\($0).example")! }
    }

    @Test func rankingPutsHealthyRelaysFirstAndKeepsTheOrderGivenOtherwise() async {
        let health = health()
        let (resting, paused, fresh, steady) = (relays("resting")[0], relays("paused")[0], relays("fresh")[0],
                                                relays("steady")[0])
        await fail(resting, times: 3, in: health)
        await health.record(.refusal(.blocked), from: paused)

        #expect(await health.ranked([resting, paused, fresh, steady]) == [fresh, steady, resting, paused])
    }

    @Test func rankingPutsRelaysThatSucceededLastFirstThenTheFasterToConnect() async {
        let health = health()
        let urls = relays("unknown", "failedLast", "slow", "fast", "unmeasured")
        let (unknown, failedLast, slow, fast, unmeasured) = (urls[0], urls[1], urls[2], urls[3], urls[4])
        await health.recordConnection(.opened(latency: .milliseconds(50)), at: failedLast)
        await health.record(.failure, from: failedLast)
        await health.recordConnection(.opened(latency: .milliseconds(900)), at: slow)
        await health.recordConnection(.opened(latency: .milliseconds(120)), at: fast)
        await health.record(.success, from: unmeasured)

        #expect(await health.ranked(urls) == [fast, slow, unmeasured, failedLast, unknown])
    }

    // MARK: Following a connection

    /// Follows a connection that moves through `states`, and returns once the health has taken each in.
    func follow(_ states: [WebSocketConnection.State], in health: RelayHealth) async {
        let (updates, continuation) = AsyncStream.makeStream(of: WebSocketConnection.State.self)
        for state in states {
            continuation.yield(state)
        }
        continuation.finish()
        await health.follow(updates, of: relayURL).value
    }

    /// Three attempts that each end in `ending`.
    func attempts(endingIn ending: WebSocketConnection.State) -> [WebSocketConnection.State] {
        Array(repeating: [.connecting, ending], count: 3).flatMap(\.self)
    }

    @Test func aFollowedConnectionCountsEachAttemptThatFails() async {
        let health = health()
        await follow(attempts(endingIn: .waitingToRetry(until: fixedNow, after: .timedOut)), in: health)
        #expect(await health.state(of: relayURL).restingUntil == inSeconds(60))
    }

    @Test func aFollowedConnectionStoppedCancelledOrWithoutARouteCountsAgainstNoRelay() async {
        let health = health()
        await follow(attempts(endingIn: .closed(.stopped)), in: health)
        await follow(attempts(endingIn: .closed(.cancelled)), in: health)
        await follow(attempts(endingIn: .waitingToRetry(until: fixedNow, after: .routeUnavailable)), in: health)
        await follow(attempts(endingIn: .waitingForNetwork), in: health)
        #expect(await health.state(of: relayURL).isHealthy)
    }

    @Test func aFollowedSocketThatDropsOnceOpenIsNoFailedAttempt() async {
        let health = health()
        let drop = WebSocketConnection.State.waitingToRetry(
            until: fixedNow,
            after: .connectionFailed(.networkConnectionLost)
        )
        await follow(Array(repeating: [.connecting, .open, drop], count: 3).flatMap(\.self), in: health)
        #expect(await health.state(of: relayURL).isHealthy)
    }

    @Test func aHandshakeRefusedForGoodIsABrokenAnswerAndOneWorthRetryingAFailure() async {
        let health = health()
        await follow([.connecting, .closed(.handshakeRejected(statusCode: 404, retryAfter: nil))], in: health)
        #expect(await health.state(of: relayURL).restingUntil == inSeconds(21_600))

        let other = self.health()
        let busy = WebSocketConnection.State.waitingToRetry(
            until: fixedNow,
            after: .handshakeRejected(statusCode: 503, retryAfter: nil)
        )
        await follow([.connecting, busy], in: other)
        #expect(await other.state(of: relayURL).isHealthy)
    }
}
