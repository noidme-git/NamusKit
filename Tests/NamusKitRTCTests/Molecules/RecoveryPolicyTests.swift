import Testing
@testable import NamusKitRTC

struct RecoveryPolicyTests {
    let policy = RecoveryPolicy.standard

    @Test("A connection still checking pairs renegotiates on its ICE session; one that connected or failed restarts")
    func recoveryWay() {
        #expect(policy.recovery(hasConnected: false, hasICEFailed: false) == .renegotiate)
        #expect(policy.recovery(hasConnected: true, hasICEFailed: false) == .restartICE)
        #expect(policy.recovery(hasConnected: false, hasICEFailed: true) == .restartICE)
        #expect(policy.recovery(hasConnected: true, hasICEFailed: true) == .restartICE)
    }

    @Test("Nothing recovers within three seconds of a pair being selected")
    func pairSettles() {
        #expect(policy.earliestRecovery(due: .seconds(10), pairSelected: nil) == .seconds(10))
        #expect(policy.earliestRecovery(due: .seconds(10), pairSelected: .seconds(9)) == .seconds(12))
        #expect(policy.earliestRecovery(due: .seconds(10), pairSelected: .seconds(7)) == .seconds(10))
        #expect(policy.earliestRecovery(due: .seconds(10), pairSelected: .seconds(5)) == .seconds(10))
    }

    @Test("Retries wait 10 seconds, then half as long again each time, up to 30")
    func retries() {
        let delays = (0...6).map(policy.retryDelay(afterAttempt:))
        #expect(delays == [
            .seconds(10), .seconds(10), .seconds(15), .milliseconds(22_500), .seconds(30), .seconds(30), .seconds(30)
        ])
    }

    @Test("A longest delay below the first is the first")
    func longestBelowFirst() {
        let policy = RecoveryPolicy(initialRetryDelay: .seconds(10), maximumRetryDelay: .seconds(5))
        #expect(policy.retryDelay(afterAttempt: 3) == .seconds(10))
    }
}
