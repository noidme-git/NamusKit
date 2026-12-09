@testable import NamusKitTor
import Testing

/// The bootstrap policy: its defaults and its restart delays.
struct PolicyTests {
    @Test func theDefaultsLeaveASlowNetworkTimeAndCheckAReadyEngineRarely() {
        let policy = BootstrapPolicy()
        #expect(policy.timeout == .seconds(75))
        #expect(policy.afterTimeout == .keepTrying)
        #expect(policy.checkInterval == .seconds(1))
        #expect(policy.readyCheckInterval == .seconds(10))
        #expect(policy.maximumRestarts == 3)
        #expect(policy.initialRestartDelay == .seconds(2))
        #expect(policy.maximumRestartDelay == .seconds(60))
    }

    @Test func restartsWaitTwiceAsLongEachTime() {
        let policy = BootstrapPolicy(initialRestartDelay: .seconds(3))
        #expect(policy.delay(beforeRestart: 1) == .seconds(3))
        #expect(policy.delay(beforeRestart: 2) == .seconds(6))
        #expect(policy.delay(beforeRestart: 3) == .seconds(12))
        #expect(policy.delay(beforeRestart: 0) == .seconds(3))
    }

    @Test func aRestartDelayStopsAtItsMaximum() {
        let policy = BootstrapPolicy(initialRestartDelay: .seconds(2), maximumRestartDelay: .seconds(60))
        #expect(policy.delay(beforeRestart: 5) == .seconds(32))
        #expect(policy.delay(beforeRestart: 6) == .seconds(60))
        #expect(policy.delay(beforeRestart: 17) == .seconds(60))
        #expect(policy.delay(beforeRestart: .max) == .seconds(60))
    }

    @Test func aFirstDelayAboveTheMaximumIsCappedToo() {
        let policy = BootstrapPolicy(initialRestartDelay: .seconds(90), maximumRestartDelay: .seconds(60))
        #expect(policy.delay(beforeRestart: 1) == .seconds(60))
    }

    @Test func aNegativeRestartCountMeansNoRestarts() {
        #expect(BootstrapPolicy(maximumRestarts: -2).maximumRestarts == 0)
    }
}
