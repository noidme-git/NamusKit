import Foundation
@testable import NamusKitTor
import Synchronization
import Testing

/// The sessions traffic goes on, under each routing policy.
@Suite(.timeLimit(.minutes(1)))
struct TorSessionsTests {
    /// A setting a test flips between requests.
    final class Setting: Sendable {
        private let value: Mutex<Bool>
        init(_ value: Bool) { self.value = Mutex(value) }
        var isOn: Bool {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    private func makeSessions(
        client: InMemoryTorClient,
        policy: RoutingPolicy = RoutingPolicy(),
        setting: Setting = Setting(true)
    ) -> TorSessions {
        TorSessions(
            client: client,
            policy: policy,
            isAddressHidden: { setting.isOn },
            configure: { $0.httpAdditionalHeaders = ["Accept": "application/json"] }
        )
    }

    @Test func trafficGoesDirectlyWhileTheAddressIsntHidden() async throws {
        let client = InMemoryTorClient(state: .failed(.engineExited))
        let sessions = makeSessions(client: client, setting: Setting(false))
        let routed = try await sessions.session()
        #expect(routed.path == .direct)
        #expect(routed.session.configuration.proxyConfigurations.isEmpty)
        #expect(routed.session.configuration.httpAdditionalHeaders?["Accept"] as? String == "application/json")
        #expect(client.startCount == 0)
    }

    @Test func trafficGoesThroughTorWhileTheAddressIsHidden() async throws {
        let client = InMemoryTorClient(state: .ready(testRoute))
        let sessions = makeSessions(client: client)
        let routed = try await sessions.session()
        #expect(routed.path == .tor)
        #expect(routed.session.configuration.proxyConfigurations.count == 1)
        #expect(routed.session.configuration.httpCookieStorage == nil)
        #expect(routed.session.configuration.httpAdditionalHeaders?["Accept"] as? String == "application/json")
    }

    @Test func anAlwaysPolicyUsesTorWhateverTheSetting() async throws {
        let client = InMemoryTorClient(state: .ready(testRoute))
        let sessions = makeSessions(client: client, policy: RoutingPolicy(usage: .always), setting: Setting(false))
        #expect(try await sessions.session().path == .tor)
    }

    @Test func theSettingIsReadForEverySession() async throws {
        let setting = Setting(false)
        let client = InMemoryTorClient(state: .ready(testRoute))
        let sessions = makeSessions(client: client, setting: setting)
        #expect(try await sessions.session().path == .direct)
        setting.isOn = true
        #expect(try await sessions.session().path == .tor)
        setting.isOn = false
        #expect(try await sessions.session().path == .direct)
    }

    @Test func sessionsAreReusedUntilTheRouteChanges() async throws {
        let client = InMemoryTorClient(state: .ready(testRoute))
        let setting = Setting(true)
        let sessions = makeSessions(client: client, setting: setting)
        let first = try await sessions.session().session
        #expect(try await sessions.session().session === first)

        client.move(to: .ready(TorRoute(proxy: .loopback(port: 39_052))))
        let moved = try await sessions.session().session
        #expect(moved !== first)
        #expect(try await sessions.session().session === moved)

        setting.isOn = false
        let direct = try await sessions.session().session
        #expect(try await sessions.session().session === direct)
        #expect(direct !== moved)
    }

    @Test func aSessionWaitsForAStartingClient() async throws {
        let client = InMemoryTorClient(state: .starting(progress: 0.2))
        let sessions = makeSessions(client: client)
        let routed = Task { try await sessions.session() }
        client.move(to: .ready(testRoute))
        #expect(try await routed.value.path == .tor)
    }

    @Test(arguments: [TorState.off, .failed(.bootstrapTimedOut), .failed(.startFailed(code: 4))])
    func theDefaultPolicyRefusesWhenTorCantCarryTheTraffic(state: TorState) async {
        let client = InMemoryTorClient(state: state)
        let sessions = makeSessions(client: client)
        let expected: TorError = if case .failed(let error) = state { error } else { .notRunning }
        await #expect(throws: expected) { try await sessions.session() }
        #expect(client.startCount == 0)
    }

    @Test func aPolicyThatAllowsTheDirectRouteSaysSoInThePath() async throws {
        let client = InMemoryTorClient(state: .failed(.bootstrapTimedOut))
        let sessions = makeSessions(client: client, policy: RoutingPolicy(onFailure: .useDirectRoute))
        let routed = try await sessions.session()
        #expect(routed.path == .directAfterTorFailure(.bootstrapTimedOut))
        #expect(routed.path.revealsAddress)
        #expect(routed.session.configuration.proxyConfigurations.isEmpty)
    }

    @Test func aCancelledWaitNeverFallsBack() async {
        let client = InMemoryTorClient(state: .starting(progress: 0.2))
        let sessions = makeSessions(client: client, policy: RoutingPolicy(onFailure: .useDirectRoute))
        let routed = Task { try await sessions.session() }
        routed.cancel()
        await #expect(throws: TorError.cancelled) { try await routed.value }
    }
}
