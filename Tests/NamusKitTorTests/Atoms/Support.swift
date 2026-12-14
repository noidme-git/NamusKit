import Foundation
import NamusKitCore
import NamusKitTesting
@testable import NamusKitTor

/// The directory tests give a client: a path that a log must never carry.
let testDataDirectory = URL(filePath: "/private/var/tests/alice-tor-state", directoryHint: .isDirectory)

/// A proxy on a port no log must carry.
let testProxy = SOCKSProxy(checkedHost: "127.0.0.1", port: 39_051)

/// Another proxy, on another port no log must carry, for a proxy that moves.
let movedProxy = SOCKSProxy(checkedHost: "127.0.0.1", port: 39_052)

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
    let policy: BootstrapPolicy
    let client: EmbeddedTorClient

    init(policy: BootstrapPolicy = BootstrapPolicy(), socksPort: UInt16 = 0) {
        self.policy = policy
        client = EmbeddedTorClient(
            engine: engine,
            dataDirectory: testDataDirectory,
            socksPort: socksPort,
            policy: policy,
            clock: clock,
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
    }

    /// Starts the client and waits for its first check of the engine to end, in the sleep before its next.
    ///
    /// The client's watcher makes that check in a task of its own, which may run before `start()` returns or well
    /// after it, so a test that changes the engine first can't know which check sees the change. After this, the next
    /// check sees it, on the clock. The engine must start, or there's no check to wait for.
    func startAndWaitForTheFirstCheck() async {
        await client.start()
        await clock.waitForSleepers(count: 1)
    }

    /// Starts the client and brings it to ready on `testProxy` at its second check, on the tick: the first sees the
    /// bootstrap under way, so a ready client's next check is a whole `readyCheckInterval` after this returns.
    func startReady() async {
        await startAndWaitForTheFirstCheck()
        engine.finishBootstrap(on: testProxy)
        await tick(clock, by: policy.checkInterval)
        await waitForState(of: client, .ready(testProxy))
    }

    /// Moves the clock on to a ready client's next check.
    func tickReadyCheck() async {
        await tick(clock, by: policy.readyCheckInterval)
    }
}
