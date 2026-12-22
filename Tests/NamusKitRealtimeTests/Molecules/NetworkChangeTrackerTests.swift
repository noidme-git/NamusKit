@testable import NamusKitRealtime
import Testing

struct NetworkChangeTrackerTests {
    private func tracker(settling settleTime: Duration = .seconds(1)) -> NetworkChangeTracker {
        NetworkChangeTracker(settleTime: settleTime)
    }

    @Test func theFirstNetworkIsWhereThingsStart() {
        var tracker = tracker()
        #expect(tracker.observe(.homeWiFi, at: .zero) == nil)
        #expect(tracker.current == .homeWiFi)
        #expect(tracker.settleDeadline == nil)
    }

    @Test func beforeAnyPathTheNetworkCountsAsAvailable() {
        let tracker = tracker()
        #expect(tracker.isAvailable)
    }

    @Test func anotherNetworkIsAChangeOnceItHasHeld() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        #expect(tracker.observe(.cellular, at: .seconds(5)) == nil)
        #expect(tracker.settleDeadline == .seconds(6))
        #expect(tracker.settle(at: .milliseconds(5_999)) == nil)
        #expect(tracker.settle(at: .seconds(6)) == .seconds(5))
        #expect(tracker.current == .cellular)
        #expect(tracker.settleDeadline == nil)
    }

    @Test func aNetworkThatFlipsBackIsNoChange() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        _ = tracker.observe(.cellular, at: .seconds(5))
        #expect(tracker.observe(.homeWiFi, at: .milliseconds(5_500)) == nil)
        #expect(tracker.settleDeadline == nil)
        #expect(tracker.settle(at: .seconds(10)) == nil)
        #expect(tracker.current == .homeWiFi)
    }

    @Test func aNetworkSeenAgainKeepsTheTimeItFirstCame() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        _ = tracker.observe(.cellular, at: .seconds(5))
        #expect(tracker.observe(.cellular, at: .milliseconds(5_900)) == nil)
        #expect(tracker.settleDeadline == .seconds(6))
    }

    @Test func aChangeOfCostOnTheSameNetworkIsNoChange() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        let lowDataMode = NetworkPath(interface: .wifi, identifier: "home", isConstrained: true)
        #expect(tracker.observe(lowDataMode, at: .seconds(5)) == nil)
        #expect(tracker.settleDeadline == nil)
        #expect(tracker.settle(at: .seconds(10)) == nil)
    }

    @Test func aPendingNetworkWhoseCostChangesKeepsTheTimeItFirstCame() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        _ = tracker.observe(.cellular, at: .seconds(5))
        let lowDataMode = NetworkPath(interface: .cellular, isConstrained: true)
        #expect(tracker.observe(lowDataMode, at: .milliseconds(5_900)) == nil)
        #expect(tracker.settleDeadline == .seconds(6))
    }

    @Test func aDifferentPendingNetworkStartsTheWaitAgain() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        _ = tracker.observe(.cellular, at: .seconds(5))
        _ = tracker.observe(.officeWiFi, at: .milliseconds(5_500))
        #expect(tracker.settleDeadline == .milliseconds(6_500))
        #expect(tracker.settle(at: .milliseconds(6_500)) == .milliseconds(5_500))
        #expect(tracker.current == .officeWiFi)
    }

    @Test func theSameNetworkBackAfterNoneIsAChange() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        #expect(tracker.observe(.unavailable, at: .seconds(5)) == nil)
        #expect(tracker.isAvailable == false)
        #expect(tracker.observe(.homeWiFi, at: .seconds(7)) == nil)
        #expect(tracker.isAvailable)
        #expect(tracker.settle(at: .seconds(8)) == .seconds(7))
    }

    @Test func losingTheNetworkDropsAPendingChange() {
        var tracker = tracker()
        _ = tracker.observe(.homeWiFi, at: .zero)
        _ = tracker.observe(.cellular, at: .seconds(5))
        _ = tracker.observe(.unavailable, at: .milliseconds(5_500))
        #expect(tracker.settleDeadline == nil)
        #expect(tracker.settle(at: .seconds(10)) == nil)
    }

    @Test func aFirstPathWithoutANetworkMakesTheNextNetworkAChange() {
        var tracker = tracker()
        _ = tracker.observe(.unavailable, at: .zero)
        #expect(tracker.isAvailable == false)
        _ = tracker.observe(.cellular, at: .seconds(3))
        #expect(tracker.settle(at: .seconds(4)) == .seconds(3))
    }

    @Test func withNoSettleTimeAChangeCountsAtOnce() {
        var tracker = tracker(settling: .zero)
        _ = tracker.observe(.homeWiFi, at: .zero)
        #expect(tracker.observe(.cellular, at: .seconds(2)) == .seconds(2))
    }

    @Test func pathsWithoutANetworkAreEqual() {
        #expect(NetworkPath(interface: nil, identifier: "ignored") == .unavailable)
        #expect(NetworkPath.unavailable.isAvailable == false)
        #expect(NetworkPath.homeWiFi.isAvailable)
        #expect(NetworkPath.homeWiFi != NetworkPath.officeWiFi)
        #expect(NetworkPath(interface: nil, isExpensive: true, isConstrained: true) == .unavailable)
    }

    @Test func aPathSaysWhatItsNetworkCosts() {
        let hotspot = NetworkPath(interface: .wifi, identifier: "home", isExpensive: true)
        #expect(hotspot.isExpensive)
        #expect(hotspot.isConstrained == false)
        #expect(NetworkPath.homeWiFi.isExpensive == false)
        #expect(hotspot != .homeWiFi)
    }
}
