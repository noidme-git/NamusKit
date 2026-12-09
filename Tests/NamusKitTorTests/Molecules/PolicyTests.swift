@testable import NamusKitTor
import Testing

/// The bootstrap and routing policies.
struct PolicyTests {
    @Test func theBootstrapDefaultsLeaveASlowNetworkTime() {
        let policy = BootstrapPolicy()
        #expect(policy.timeout == .seconds(75))
        #expect(policy.afterTimeout == .keepTrying)
        #expect(policy.checkInterval == .seconds(1))
        #expect(policy.restartLimit == 3)
        #expect(policy.restartDelay == .seconds(2))
    }

    @Test func restartsWaitTwiceAsLongEachTime() {
        let policy = BootstrapPolicy(restartDelay: .seconds(3))
        #expect(policy.delay(beforeRestart: 1) == .seconds(3))
        #expect(policy.delay(beforeRestart: 2) == .seconds(6))
        #expect(policy.delay(beforeRestart: 3) == .seconds(12))
        #expect(policy.delay(beforeRestart: 0) == .seconds(3))
    }

    @Test func aRestartDelayStopsGrowingInsteadOfOverflowing() {
        let policy = BootstrapPolicy(restartDelay: .seconds(1))
        #expect(policy.delay(beforeRestart: 1_000) == policy.delay(beforeRestart: 17))
    }

    @Test func aNegativeRestartLimitMeansNoRestarts() {
        #expect(BootstrapPolicy(restartLimit: -2).restartLimit == 0)
    }

    @Test func theRoutingDefaultUsesTorOnlyWhileTheAddressIsHiddenAndRefusesOnFailure() {
        let policy = RoutingPolicy()
        #expect(policy.usage == .whenAddressHidden)
        #expect(policy.onFailure == .refuse)
        #expect(policy.usesTor(isAddressHidden: true))
        #expect(!policy.usesTor(isAddressHidden: false))
    }

    @Test(arguments: [true, false])
    func anAlwaysPolicyUsesTorWhateverTheSetting(isAddressHidden: Bool) {
        #expect(RoutingPolicy(usage: .always).usesTor(isAddressHidden: isAddressHidden))
    }
}
