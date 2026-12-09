@testable import NamusKitTor
import Synchronization
import Testing

/// The stand-in client, and the proxy every client offers through `TorClient.proxy()`.
@Suite(.timeLimit(.minutes(1)))
struct InMemoryTorClientTests {
    @Test func itStartsIntoTheStateItsGivenAndStopsToOff() async {
        let client = InMemoryTorClient(stateAfterStart: .starting(progress: 0.2))
        #expect(client.state == .off)
        await client.start()
        #expect(client.state == .starting(progress: 0.2))
        await client.stop()
        #expect(client.state == .off)
        #expect(client.startCount == 1)
        #expect(client.stopCount == 1)
    }

    @Test func byDefaultItStartsReadyOnTheStandardPort() async {
        let client = InMemoryTorClient()
        await client.start()
        #expect(client.state == .ready(SOCKSProxy(host: "127.0.0.1", port: 9050)!))
    }

    @Test func aStartWhileStartingOrReadyChangesNothing() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.7))
        await client.start()
        #expect(client.state == .starting(progress: 0.7))
        #expect(client.startCount == 1)
    }

    @Test func aStartAfterAFailureStartsAgain() async {
        let client = InMemoryTorClient(state: .failed(.engineExited))
        await client.start()
        #expect(client.state == .ready(.standardTor))
    }

    @Test func itsStreamFollowsTheStatesItsMovedTo() async {
        let client = InMemoryTorClient()
        var iterator = client.stateUpdates().makeAsyncIterator()
        client.move(to: .starting(progress: 0.5))
        client.move(to: .ready(testProxy))
        #expect(await iterator.next() == .off)
        #expect(await iterator.next() == .starting(progress: 0.5))
        #expect(await iterator.next() == .ready(testProxy))
    }

    // MARK: The proxy

    @Test func theProxyIsTheReadyClientsProxy() async throws {
        let client = InMemoryTorClient(state: .ready(testProxy))
        #expect(try await client.proxy() == testProxy)
    }

    @Test func theProxyWaitsForAStartingClient() async throws {
        let client = InMemoryTorClient(state: .starting(progress: 0))
        let isFinished = Mutex(false)
        let proxy = Task {
            defer { isFinished.withLock { $0 = true } }
            return try await client.proxy()
        }
        await client.waitForWatchers(count: 1)
        client.move(to: .starting(progress: 0.5))
        #expect(isFinished.withLock { $0 } == false)
        client.move(to: .ready(testProxy))
        #expect(try await proxy.value == testProxy)
    }

    @Test func theProxyOfAnOffClientFailsAtOnceAndDoesntStartIt() async {
        let client = InMemoryTorClient()
        await #expect(throws: TorError.notRunning) { try await client.proxy() }
        #expect(client.startCount == 0)
    }

    @Test(arguments: [TorError.bootstrapTimedOut, .engineExited, .startFailed(code: 2)])
    func theProxyOfAFailedClientThrowsItsReason(error: TorError) async {
        let client = InMemoryTorClient(state: .failed(error))
        await #expect(throws: error) { try await client.proxy() }
    }

    @Test func theProxyThrowsWhenTheClientFailsWhileItWaits() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.1))
        let proxy = Task { try await client.proxy() }
        await client.waitForWatchers(count: 1)
        client.move(to: .failed(.bootstrapTimedOut))
        await #expect(throws: TorError.bootstrapTimedOut) { try await proxy.value }
    }

    @Test func theProxyThrowsWhenTheClientStopsWhileItWaits() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.1))
        let proxy = Task { try await client.proxy() }
        await client.waitForWatchers(count: 1)
        await client.stop()
        await #expect(throws: TorError.notRunning) { try await proxy.value }
    }

    @Test func aCancelledWaitForTheProxyThrowsCancelled() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.1))
        let proxy = Task { try await client.proxy() }
        await client.waitForWatchers(count: 1)
        proxy.cancel()
        await #expect(throws: TorError.cancelled) { try await proxy.value }
    }
}
