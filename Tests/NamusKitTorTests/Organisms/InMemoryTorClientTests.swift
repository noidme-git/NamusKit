@testable import NamusKitTor
import Testing

/// The stand-in client, and the route every client offers through `TorClient.route()`.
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
        #expect(client.state == .ready(TorRoute(proxy: .loopback(port: 9050))))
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
        #expect(client.state == .ready(TorRoute(proxy: .loopback(port: 9050))))
    }

    @Test func itsStreamFollowsTheStatesItsMovedTo() async {
        let client = InMemoryTorClient()
        var iterator = client.stateUpdates().makeAsyncIterator()
        client.move(to: .starting(progress: 0.5))
        client.move(to: .ready(testRoute))
        #expect(await iterator.next() == .off)
        #expect(await iterator.next() == .starting(progress: 0.5))
        #expect(await iterator.next() == .ready(testRoute))
    }

    // MARK: The route

    @Test func theRouteIsTheReadyClientsRoute() async throws {
        let client = InMemoryTorClient(state: .ready(testRoute))
        #expect(try await client.route() == testRoute)
    }

    @Test func theRouteWaitsForAStartingClient() async throws {
        let client = InMemoryTorClient(state: .starting(progress: 0))
        let route = Task { try await client.route() }
        client.move(to: .starting(progress: 0.5))
        client.move(to: .ready(testRoute))
        #expect(try await route.value == testRoute)
    }

    @Test func theRouteOfAnOffClientFailsAtOnceAndDoesntStartIt() async {
        let client = InMemoryTorClient()
        await #expect(throws: TorError.notRunning) { try await client.route() }
        #expect(client.startCount == 0)
    }

    @Test(arguments: [TorError.bootstrapTimedOut, .engineExited, .startFailed(code: 2)])
    func theRouteOfAFailedClientThrowsItsReason(error: TorError) async {
        let client = InMemoryTorClient(state: .failed(error))
        await #expect(throws: error) { try await client.route() }
    }

    @Test func theRouteThrowsWhenTheClientFailsWhileItWaits() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.1))
        let route = Task { try await client.route() }
        client.move(to: .failed(.bootstrapTimedOut))
        await #expect(throws: TorError.bootstrapTimedOut) { try await route.value }
    }

    @Test func aCancelledWaitForTheRouteThrowsCancelled() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.1))
        let route = Task { try await client.route() }
        route.cancel()
        await #expect(throws: TorError.cancelled) { try await route.value }
    }
}
