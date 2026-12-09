import Foundation
import NamusKitCore
import NamusKitTesting
@testable import NamusKitTor
import Synchronization
import Testing

/// Every operation in this kit that starts or stops Tor, changes state, decides (a timeout, a restart, a path, a
/// refusal, a fallback, a session made or reused) or fails writes to the log it's given: at the level docs/KITS.md
/// sets, under its part's category, and never with the proxy's address or port, the data directory, a host, or an
/// isolation key.
///
/// The tests drive the template, so they sit with the templates.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    /// Text no entry may carry: the data directory, the proxy's host and ports, and the isolation key.
    static let personalText = ["alice", "/private", "127.0.0.1", "39051", "39052", "9150", "example"]

    // MARK: The embedded client

    @Test func aClientLogsItsLife() async {
        let harness = ClientHarness(socksPort: 9150)
        await harness.client.start()
        harness.engine.progress(to: 40)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .starting(progress: 0.4))
        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testRoute))
        await harness.client.start()
        await harness.client.stop()
        await harness.client.stop()

        expectEntry(harness.sink, .info, "tor", "Starting")
        expectEntry(harness.sink, .debug, "tor", "Now starting")
        expectEntry(harness.sink, .debug, "tor", "The engine started; following its bootstrap")
        expectEntry(harness.sink, .debug, "tor", "Bootstrap at 40%")
        expectEntry(harness.sink, .info, "tor", "Ready in ")
        expectEntry(harness.sink, .debug, "tor", "Now ready")
        expectEntry(harness.sink, .debug, "tor", "Already ready; the start changes nothing")
        expectEntry(harness.sink, .info, "tor", "Stopping, from ready")
        expectEntry(harness.sink, .debug, "tor", "Now off")
        expectEntry(harness.sink, .debug, "tor", "The engine stopped")
        expectEntry(harness.sink, .debug, "tor", "Already off; the stop changes nothing")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsAStartTheEngineRefuses() async {
        let harness = ClientHarness()
        harness.engine.failStarts(with: .startFailed(code: -7))
        await harness.client.start()

        expectEntry(harness.sink, .error, "tor", "The engine didn't start: TorError.startFailed -7")
        expectEntry(harness.sink, .debug, "tor", "Now failed")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsATimeoutItKeepsTryingAfter() async {
        let harness = ClientHarness(policy: BootstrapPolicy(timeout: .seconds(10), checkInterval: .seconds(5)))
        await harness.client.start()
        harness.engine.progress(to: 30)
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
        await harness.client.start()
        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .ready(testRoute))
        await harness.client.stop()

        expectEntry(
            harness.sink,
            .warning,
            "tor",
            "Not ready within 10.0 seconds, at 30%: reported; the bootstrap goes on"
        )
        expectEntry(
            harness.sink,
            .info,
            "tor",
            "Starting again: the bootstrap under way goes on, for another 10.0 seconds"
        )
        expectEntry(harness.sink, .info, "tor", "Ready in ")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsReadinessAfterItsTimeout() async {
        let harness = ClientHarness(policy: BootstrapPolicy(timeout: .seconds(10), checkInterval: .seconds(5)))
        await harness.client.start()
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .ready(testRoute))
        await harness.client.stop()

        expectEntry(harness.sink, .notice, "tor", ", after its timeout")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsATimeoutThatStopsTheEngine() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            timeout: .seconds(10),
            afterTimeout: .stop,
            checkInterval: .seconds(5)
        ))
        await harness.client.start()
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await harness.engine.waitForCalls(count: 2)

        expectEntry(harness.sink, .error, "tor", "Not ready within 10.0 seconds, at 0%: stopping the engine")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsRestartsAndGivingUp() async {
        let harness = ClientHarness(policy: BootstrapPolicy(restartLimit: 2, restartDelay: .seconds(2)))
        await harness.client.start()
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)

        harness.engine.failStarts(with: .startFailed(code: -1))
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(4))
        await harness.engine.waitForCalls(count: 3)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.engineExited))

        expectEntry(
            harness.sink,
            .warning,
            "tor",
            "The engine's run ended on its own, before it was ready; restart 1 of 2 in 2.0 seconds"
        )
        expectEntry(harness.sink, .debug, "tor", "The engine started again")
        expectEntry(harness.sink, .warning, "tor", "The engine didn't start again: TorError.startFailed -1")
        expectEntry(
            harness.sink,
            .error,
            "tor",
            "The engine's run ended on its own after 2 restart(s) in a row; giving up"
        )
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsAProxyThatMovesOrCloses() async {
        let harness = ClientHarness()
        await harness.startReady()
        harness.engine.listen(on: 39_052)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client) { $0.route?.proxy.port == 39_052 }
        harness.engine.listen(on: nil)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client) { !$0.isReady }

        expectEntry(harness.sink, .notice, "tor", "The proxy moved; the route changed")
        expectEntry(harness.sink, .warning, "tor", "The proxy stopped accepting connections; waiting for it again")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsStopsThatOvertakeStarts() async {
        let harness = ClientHarness()
        harness.engine.holdStarts()
        let first = Task { await harness.client.start() }
        await harness.engine.waitForCalls(count: 1)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await harness.client.stop() }
            await waitForState(of: harness.client, .off)
            group.addTask { await harness.client.start() }
            await waitForState(of: harness.client, .starting(progress: 0))
            group.addTask { await harness.client.stop() }
            await waitForState(of: harness.client, .off)
            harness.engine.releaseStarts()
            await first.value
        }

        expectEntry(harness.sink, .debug, "tor", "A stop came while the engine started; it stops next")
        expectEntry(harness.sink, .debug, "tor", "A stop overtook the start before it reached the engine")
        expectNothingPersonal(harness.sink)
    }

    // MARK: The sessions

    @Test func sessionsLogThePathAndEachSession() async throws {
        let sink = InMemoryLogSink()
        let setting = Flag(false)
        let client = InMemoryTorClient(state: .ready(testRoute))
        let sessions = TorSessions(
            client: client,
            isAddressHidden: { setting.isOn },
            isolationKey: "alice-account",
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
        _ = try await sessions.session()
        _ = try await sessions.session()
        setting.isOn = true
        _ = try await sessions.session()
        _ = try await sessions.session()
        client.move(to: .ready(TorRoute(proxy: .loopback(port: 39_052))))
        _ = try await sessions.session()

        expectEntry(sink, .notice, "tor.sessions", "Traffic goes directly, as the policy doesn't use Tor now")
        expectEntry(sink, .debug, "tor.sessions", "Made the direct session")
        expectEntry(sink, .debug, "tor.sessions", "Reused the direct session")
        expectEntry(sink, .notice, "tor.sessions", "Traffic goes through Tor")
        expectEntry(sink, .debug, "tor.sessions", "Made a Tor session")
        expectEntry(sink, .debug, "tor.sessions", "Reused the Tor session")
        expectEntry(sink, .debug, "tor.sessions", "The route changed; the old Tor session finishes its tasks")
        expectNothingPersonal(sink)
    }

    @Test func sessionsLogRefusalsFallbacksAndCancelledWaits() async {
        let sink = InMemoryLogSink()
        let log = Log(category: "test", sink: sink, minimumLevel: .debug)
        let refusing = TorSessions(
            client: InMemoryTorClient(state: .failed(.bootstrapTimedOut)),
            isAddressHidden: { true },
            log: log
        )
        _ = try? await refusing.session()
        let fallingBack = TorSessions(
            client: InMemoryTorClient(state: .failed(.engineExited)),
            policy: RoutingPolicy(onFailure: .useDirectRoute),
            isAddressHidden: { true },
            log: log
        )
        _ = try? await fallingBack.session()
        let waiting = TorSessions(
            client: InMemoryTorClient(state: .starting(progress: 0)),
            isAddressHidden: { true },
            log: log
        )
        let cancelled = Task { try await waiting.session() }
        cancelled.cancel()
        _ = try? await cancelled.value

        expectEntry(
            sink,
            .error,
            "tor.sessions",
            "Tor can't carry the traffic: TorError.bootstrapTimedOut; refused, nothing goes directly"
        )
        expectEntry(
            sink,
            .warning,
            "tor.sessions",
            """
            Tor can't carry the traffic: TorError.engineExited; it goes directly, as the policy allows, revealing the \
            device's address
            """
        )
        expectEntry(sink, .debug, "tor.sessions", "The wait for Tor was cancelled")
        expectNothingPersonal(sink)
    }

    // MARK: The template

    @Test func aPrivateNetworkLogsTheSettingAndWhatItDoesForIt() async {
        let sink = InMemoryLogSink()
        let network = PrivateNetwork(
            client: InMemoryTorClient(),
            isAddressHidden: false,
            isolationKey: "alice-account",
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
        await network.start()
        await network.setAddressHidden(true)
        await network.setAddressHidden(true)
        await network.stop()

        expectEntry(sink, .info, "tor.network", "Stopping Tor, as the policy doesn't use it now")
        expectEntry(sink, .notice, "tor.network", "Address hiding turned on")
        expectEntry(sink, .info, "tor.network", "Starting Tor, as the policy uses it now")
        expectEntry(sink, .debug, "tor.network", "The address setting didn't change")
        expectEntry(sink, .info, "tor.network", "Stopping Tor, as asked")
        expectNothingPersonal(sink)
    }
}
