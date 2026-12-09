import Foundation
@testable import NamusKitTor
import Testing

/// The kit's values: states, proxies, errors and engine statuses.
struct ValueTests {
    @Test func onlyAReadyStateHasAProxy() {
        #expect(TorState.ready(testProxy).proxy == testProxy)
        #expect(TorState.ready(testProxy).isReady)
        for state in [TorState.off, .starting(progress: 0.5), .failed(.bootstrapTimedOut)] {
            #expect(state.proxy == nil)
            #expect(!state.isReady)
        }
    }

    @Test func aStatesNameNeverCarriesItsProxy() {
        #expect(TorState.ready(testProxy).name == "ready")
        #expect(TorState.starting(progress: 0.3).name == "starting")
        #expect(TorState.failed(.engineExited).name == "failed")
        #expect(TorState.off.name == "off")
    }

    @Test func aLoopbackProxyListensOnIPv4Loopback() {
        let proxy = SOCKSProxy.loopback(port: 9150)
        #expect(proxy?.host == "127.0.0.1")
        #expect(proxy?.port == 9150)
        #expect(proxy == SOCKSProxy(host: "127.0.0.1", port: 9150))
    }

    @Test func aProxyNeedsAHostAndAPort() {
        #expect(SOCKSProxy(host: "127.0.0.1", port: 0) == nil)
        #expect(SOCKSProxy.loopback(port: 0) == nil)
        #expect(SOCKSProxy(host: "", port: 9050) == nil)
        #expect(SOCKSProxy(host: "::1", port: 9050)?.host == "::1")
    }

    @Test func proxiesDifferWhenTheirAddressesDo() {
        #expect(testProxy != movedProxy)
        #expect(SOCKSProxy(host: "::1", port: 39_051) != testProxy)
        #expect(SOCKSProxy.loopback(port: 39_051) == testProxy)
    }

    @Test(arguments: [
        (TorError.notRunning, "TorError.notRunning"),
        (.startFailed(code: -3), "TorError.startFailed -3"),
        (.bootstrapTimedOut, "TorError.bootstrapTimedOut"),
        (.engineExited, "TorError.engineExited"),
        (.cancelled, "TorError.cancelled")
    ])
    func anErrorLogsItsCaseAndCodeOnly(error: TorError, expected: String) {
        #expect(error.logDescription == expected)
    }

    @Test(arguments: [(-20, 0.0), (0, 0.0), (45, 0.45), (100, 1.0), (180, 1.0)])
    func anEnginesProgressIsAClampedFraction(percent: Int, fraction: Double) {
        let status = TorEngineStatus(isRunning: true, bootstrapPercent: percent, proxy: nil)
        #expect(status.progress == fraction)
    }

    @Test func anEngineOffersItsProxyOnlyOnceBootstrappedAndListening() {
        let ipv6 = SOCKSProxy(host: "::1", port: 39_051)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 100, proxy: testProxy).readyProxy == testProxy)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 120, proxy: testProxy).readyProxy == testProxy)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 100, proxy: ipv6).readyProxy == ipv6)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 99, proxy: testProxy).readyProxy == nil)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 100, proxy: nil).readyProxy == nil)
        #expect(TorEngineStatus(isRunning: false, bootstrapPercent: 100, proxy: testProxy).readyProxy == nil)
    }
}
