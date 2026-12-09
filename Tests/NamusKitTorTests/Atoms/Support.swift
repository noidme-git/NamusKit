import Foundation
import NamusKitCore
import NamusKitTesting
@testable import NamusKitTor

/// The directory tests give a client: a path that a log must never carry.
let testDataDirectory = URL(filePath: "/private/var/tests/alice-tor-state", directoryHint: .isDirectory)

/// A route on a port no log must carry.
let testRoute = TorRoute(proxy: .loopback(port: 39_051))

/// Returns the first state of `client` that `isWanted` accepts, waiting for it.
@discardableResult
func waitForState(
    of client: some TorClient,
    where isWanted: (TorState) -> Bool
) async -> TorState? {
    for await state in client.stateUpdates() where isWanted(state) {
        return state
    }
    return nil
}

/// Returns once `client` is in `wanted`.
func waitForState(of client: some TorClient, _ wanted: TorState) async {
    await waitForState(of: client) { $0 == wanted }
}

/// Moves `clock` on by `duration` once something sleeps on it, such as a client's next check.
func tick(_ clock: ManualClock, by duration: Duration) async {
    await clock.waitForSleepers(count: 1)
    clock.advance(by: duration)
}

/// A client on a scripted engine and a hand-moved clock, logging to memory.
struct ClientHarness {
    let engine = ScriptedTorEngine()
    let clock = ManualClock()
    let sink = InMemoryLogSink()
    let client: EmbeddedTorClient

    init(policy: BootstrapPolicy = BootstrapPolicy(), socksPort: UInt16 = 0) {
        client = EmbeddedTorClient(
            engine: engine,
            dataDirectory: testDataDirectory,
            socksPort: socksPort,
            policy: policy,
            clock: clock,
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
    }

    /// Starts the client and brings it to ready on `testRoute`.
    func startReady() async {
        await client.start()
        engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(clock, by: .seconds(1))
        await waitForState(of: client, .ready(testRoute))
    }
}
