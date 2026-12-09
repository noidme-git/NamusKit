import Foundation
@testable import NamusKitTor
import Testing

/// The kit's values: states, routes, proxies, errors, engine statuses and paths.
struct ValueTests {
    @Test func onlyAReadyStateHasARoute() {
        #expect(TorState.ready(testRoute).route == testRoute)
        #expect(TorState.ready(testRoute).isReady)
        for state in [TorState.off, .starting(progress: 0.5), .failed(.bootstrapTimedOut)] {
            #expect(state.route == nil)
            #expect(!state.isReady)
        }
    }

    @Test func aStatesNameNeverCarriesItsRoute() {
        #expect(TorState.ready(testRoute).name == "ready")
        #expect(TorState.starting(progress: 0.3).name == "starting")
        #expect(TorState.failed(.engineExited).name == "failed")
        #expect(TorState.off.name == "off")
    }

    @Test func aLoopbackProxyListensOnIPv4Loopback() {
        let proxy = SOCKSProxy.loopback(port: 9150)
        #expect(proxy.host == "127.0.0.1")
        #expect(proxy.port == 9150)
        #expect(proxy == SOCKSProxy(host: "127.0.0.1", port: 9150))
    }

    @Test func routesDifferWhenTheirProxiesDo() {
        #expect(TorRoute(proxy: .loopback(port: 1)) != TorRoute(proxy: .loopback(port: 2)))
        #expect(TorRoute(proxy: .loopback(port: 1)) == TorRoute(proxy: .loopback(port: 1)))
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
        let status = TorEngineStatus(isRunning: true, bootstrapPercent: percent, socksPort: nil)
        #expect(status.progress == fraction)
    }

    @Test func anEngineOffersARouteOnlyOnceBootstrappedAndListening() {
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 100, socksPort: 39_051).route == testRoute)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 120, socksPort: 39_051).route == testRoute)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 99, socksPort: 39_051).route == nil)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 100, socksPort: nil).route == nil)
        #expect(TorEngineStatus(isRunning: true, bootstrapPercent: 100, socksPort: 0).route == nil)
        #expect(TorEngineStatus(isRunning: false, bootstrapPercent: 100, socksPort: 39_051).route == nil)
    }

    @Test func onlyTheTorPathHidesTheAddress() {
        #expect(!RoutedSession.Path.tor.revealsAddress)
        #expect(RoutedSession.Path.direct.revealsAddress)
        #expect(RoutedSession.Path.directAfterTorFailure(.bootstrapTimedOut).revealsAddress)
    }

    @Test func aRoutedSessionsSocketsUseItsSession() throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let routed = RoutedSession(session: session, path: .direct)
        let url = try #require(URL(string: "wss://example.invalid/socket"))
        let task = routed.webSocketTask(with: url, protocols: ["chat"])
        #expect(task.originalRequest?.url == url)
        task.cancel()
    }
}
