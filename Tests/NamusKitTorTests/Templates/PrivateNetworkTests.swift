import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitTesting
@testable import NamusKitTor
import Synchronization
import Testing

/// A client and its route wired to a private switch.
@Suite(.timeLimit(.minutes(1)))
struct PrivateNetworkTests {
    /// A switch a test flips, as the app's own store would hold it.
    final class Switch: Sendable {
        private let value: Mutex<Bool>
        init(_ value: Bool) { self.value = Mutex(value) }
        var isOn: Bool {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    /// A request every test sends.
    static let request = URLRequest(url: URL(filePath: "/"))

    /// Whether the route's next session goes through a proxy.
    func goesThroughTor(_ network: PrivateNetwork) async throws -> Bool {
        try await !network.route.session(for: Self.request).configuration.proxyConfigurations.isEmpty
    }

    @Test func applyingWhileTheSwitchIsOffLeavesTorOff() async throws {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isPrivate: { false })
        await network.apply()
        #expect(client.startCount == 0)
        #expect(client.state == .off)
        #expect(try await goesThroughTor(network) == false)
    }

    @Test func applyingWhileTheSwitchIsOnStartsTor() async throws {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isPrivate: { true })
        await network.apply()
        #expect(client.startCount == 1)
        #expect(try await goesThroughTor(network))
    }

    @Test func theSwitchStartsAndStopsTorAsItsApplied() async throws {
        let setting = Switch(false)
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isPrivate: { setting.isOn })
        await network.apply()

        setting.isOn = true
        await network.apply()
        #expect(client.state.isReady)
        #expect(try await goesThroughTor(network))

        setting.isOn = false
        await network.apply()
        #expect(client.state == .off)
        #expect(try await goesThroughTor(network) == false)
    }

    @Test func turningTheSwitchOnTellsSocketsToLeaveTheDirectRouteBeforeTorStarts() async throws {
        let setting = Switch(false)
        let engine = ScriptedTorEngine()
        let client = EmbeddedTorClient(engine: engine, dataDirectory: testDataDirectory, clock: ManualClock())
        let network = PrivateNetwork(client: client, isPrivate: { setting.isOn })
        var changes = network.route.changes().makeAsyncIterator()
        #expect(try await goesThroughTor(network) == false)
        engine.holdStarts()

        setting.isOn = true
        let turnedOn = Task { await network.apply() }
        #expect(await changes.next() != nil)
        engine.releaseStarts()
        await turnedOn.value
        #expect(client.state != .off)
    }

    @Test func turningTheSwitchOffTellsSocketsToLeaveTor() async throws {
        let setting = Switch(true)
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isPrivate: { setting.isOn })
        var changes = network.route.changes().makeAsyncIterator()
        await network.apply()
        #expect(try await goesThroughTor(network))

        setting.isOn = false
        await network.apply()
        #expect(await changes.next() != nil)
        #expect(client.state == .off)
    }

    @Test func whileTheSwitchIsOnAFailedTorIsNeverBypassed() async {
        let client = InMemoryTorClient(stateAfterStart: .failed(.bootstrapTimedOut))
        let network = PrivateNetwork(client: client, isPrivate: { true })
        await network.apply()
        let error = await #expect(throws: APIError.self) { try await network.route.session(for: Self.request) }
        #expect(TorRouteTests.isRouteUnavailable(error))
    }

    @Test func aStopStopsTorWhateverTheSwitch() async {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isPrivate: { true })
        await network.apply()
        await network.stop()
        #expect(client.state == .off)
    }

    @Test func aSwitchTurnedOnAndOffQuicklyEndsWithTheEngineStopped() async {
        let setting = Switch(true)
        let engine = ScriptedTorEngine()
        let clock = ManualClock()
        let client = EmbeddedTorClient(engine: engine, dataDirectory: testDataDirectory, clock: clock)
        let network = PrivateNetwork(client: client, isPrivate: { setting.isOn })
        engine.holdStarts()

        let turnedOn = Task { await network.apply() }
        await engine.waitForCalls(count: 1)
        setting.isOn = false
        let turnedOff = Task { await network.apply() }
        engine.releaseStarts()
        await turnedOn.value
        await turnedOff.value

        #expect(client.state == .off)
        #expect(engine.calls.map(\.isStart) == [true, false])
        #expect(clock.sleeperCount == 0)
    }
}
