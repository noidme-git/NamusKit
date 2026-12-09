import Foundation
import NamusKitAPI
@testable import NamusKitTor
import Synchronization
import Testing

/// The private route through a Tor client, alone and composed with the direct route.
@Suite(.timeLimit(.minutes(1)))
struct TorRouteTests {
    /// A request every test sends; the route never reads its destination.
    static let request = URLRequest(url: URL(filePath: "/"))

    /// Whether `error` is `APIError.routeUnavailable`.
    static func isRouteUnavailable(_ error: APIError?) -> Bool {
        if case .routeUnavailable = error { true } else { false }
    }

    /// Whether `error` is `APIError.cancelled`.
    static func isCancelled(_ error: APIError?) -> Bool {
        if case .cancelled = error { true } else { false }
    }

    private func makeRoute(client: InMemoryTorClient) -> TorRoute {
        TorRoute(client: client, configure: { $0.httpAdditionalHeaders = ["Accept": "application/json"] })
    }

    @Test func aReadyClientsSessionGoesThroughItsProxyAndKeepsNothing() async throws {
        let route = makeRoute(client: InMemoryTorClient(state: .ready(testProxy)))
        let configuration = try await route.session(for: Self.request).configuration
        let proxy = try #require(configuration.proxyConfigurations.first)
        #expect(configuration.proxyConfigurations.count == 1)
        #expect(!proxy.allowFailover)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.urlCache == nil)
        #expect(!configuration.waitsForConnectivity)
        #expect(configuration.httpAdditionalHeaders?["Accept"] as? String == "application/json")
    }

    @Test func sessionsAreReusedUntilTheProxyMoves() async throws {
        let client = InMemoryTorClient(state: .ready(testProxy))
        let route = makeRoute(client: client)
        let first = try await route.session(for: Self.request)
        #expect(try await route.session(for: Self.request) === first)

        client.move(to: .ready(movedProxy))
        let moved = try await route.session(for: Self.request)
        #expect(moved !== first)
        #expect(try await route.session(for: Self.request) === moved)
    }

    @Test func aSessionWaitsForAStartingClient() async throws {
        let client = InMemoryTorClient(state: .starting(progress: 0.2))
        let route = makeRoute(client: client)
        let isFinished = Mutex(false)
        let session = Task {
            defer { isFinished.withLock { $0 = true } }
            return try await route.session(for: Self.request)
        }
        await client.waitForWatchers(count: 1)
        client.move(to: .starting(progress: 0.6))
        #expect(isFinished.withLock { $0 } == false)
        client.move(to: .ready(testProxy))
        #expect(try await session.value.configuration.proxyConfigurations.count == 1)
    }

    @Test(arguments: [TorState.off, .failed(.bootstrapTimedOut), .failed(.startFailed(code: 4))])
    func aClientThatCantCarryTrafficMakesTheRouteUnavailable(state: TorState) async {
        let client = InMemoryTorClient(state: state)
        let route = makeRoute(client: client)
        let error = await #expect(throws: APIError.self) { try await route.session(for: Self.request) }
        #expect(Self.isRouteUnavailable(error))
        #expect(client.startCount == 0)
    }

    @Test func aClientThatStopsWhileTheRouteWaitsMakesItUnavailable() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.2))
        let route = makeRoute(client: client)
        let session = Task { try await route.session(for: Self.request) }
        await client.waitForWatchers(count: 1)
        await client.stop()
        let error = await #expect(throws: APIError.self) { try await session.value }
        #expect(Self.isRouteUnavailable(error))
    }

    @Test func aCancelledWaitThrowsCancelled() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.2))
        let route = makeRoute(client: client)
        let session = Task { try await route.session(for: Self.request) }
        await client.waitForWatchers(count: 1)
        session.cancel()
        let error = await #expect(throws: APIError.self) { try await session.value }
        #expect(Self.isCancelled(error))
    }

    // MARK: Composed with the direct route

    @Test func aSwitchableRouteTakesTorOnlyWhileTheSwitchIsOnAndNeverFallsBack() async throws {
        let isPrivate = Mutex(false)
        let client = InMemoryTorClient(state: .ready(testProxy))
        let route = SwitchableRoute(
            direct: DirectRoute(),
            private: makeRoute(client: client),
            isPrivate: { isPrivate.withLock { $0 } }
        )
        #expect(try await route.session(for: Self.request).configuration.proxyConfigurations.isEmpty)

        isPrivate.withLock { $0 = true }
        #expect(try await route.session(for: Self.request).configuration.proxyConfigurations.count == 1)

        client.move(to: .failed(.engineExited))
        let error = await #expect(throws: APIError.self) { try await route.session(for: Self.request) }
        #expect(Self.isRouteUnavailable(error))
    }
}
