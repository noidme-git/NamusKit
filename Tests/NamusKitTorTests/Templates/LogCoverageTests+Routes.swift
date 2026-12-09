import Foundation
import NamusKitCore
@testable import NamusKitTor
import Testing

/// The log entries of the Tor route and the template that wires it.
extension LogCoverageTests {
    // MARK: The route

    @Test func aRouteLogsEachSessionAndTheProxyMoving() async throws {
        let sink = InMemoryLogSink()
        let client = InMemoryTorClient(state: .ready(testProxy))
        let route = TorRoute(
            client: client,
            isolationKey: "alice-account",
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
        _ = try await route.session(for: TorRouteTests.request)
        _ = try await route.session(for: TorRouteTests.request)
        client.move(to: .ready(movedProxy))
        _ = try await route.session(for: TorRouteTests.request)

        expectEntry(sink, .debug, "tor.route", "Made a Tor session")
        expectEntry(sink, .debug, "tor.route", "Reused the Tor session")
        expectEntry(
            sink,
            .debug,
            "tor.route",
            "The proxy moved; made a new Tor session, and the old one finishes its tasks"
        )
        expectNothingPersonal(sink)
    }

    @Test func aRouteLogsTheFirstRefusalAsAnErrorAndRepeatsAtDebug() async throws {
        let sink = InMemoryLogSink()
        let client = InMemoryTorClient(state: .failed(.bootstrapTimedOut))
        let route = TorRoute(client: client, log: Log(category: "test", sink: sink, minimumLevel: .debug))
        _ = try? await route.session(for: TorRouteTests.request)
        _ = try? await route.session(for: TorRouteTests.request)
        _ = try? await route.session(for: TorRouteTests.request)
        client.move(to: .ready(testProxy))
        _ = try await route.session(for: TorRouteTests.request)

        let refusal = "Tor can't carry requests: TorError.bootstrapTimedOut; refused, nothing goes another way"
        expectEntry(sink, .error, "tor.route", refusal)
        #expect(sink.entries.filter { $0.level == .error }.count == 1)
        expectEntry(sink, .debug, "tor.route", "Still refused: TorError.bootstrapTimedOut")
        #expect(sink.entries.filter { $0.message.hasPrefix("Still refused") }.count == 2)
        expectEntry(sink, .notice, "tor.route", "Tor carries requests again")
        expectNothingPersonal(sink)
    }

    @Test func aRouteLogsACancelledWait() async {
        let sink = InMemoryLogSink()
        let client = InMemoryTorClient(state: .starting(progress: 0))
        let route = TorRoute(client: client, log: Log(category: "test", sink: sink, minimumLevel: .debug))
        let session = Task { try await route.session(for: TorRouteTests.request) }
        await client.waitForWatchers(count: 1)
        session.cancel()
        _ = try? await session.value

        expectEntry(sink, .debug, "tor.route", "The wait for Tor was cancelled")
        expectNothingPersonal(sink)
    }

    // MARK: The template

    @Test func aPrivateNetworkLogsTheSwitchAndWhatItDoesForIt() async throws {
        let sink = InMemoryLogSink()
        let setting = Flag(false)
        let network = PrivateNetwork(
            client: InMemoryTorClient(),
            isolationKey: "alice-account",
            isPrivate: { setting.isOn },
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
        await network.apply()
        setting.isOn = true
        await network.apply()
        await network.apply()
        _ = try await network.route.session(for: TorRouteTests.request)
        await network.stop()

        expectEntry(sink, .notice, "tor.network", "The private switch is off")
        expectEntry(sink, .info, "tor.network", "Stopping Tor, as the switch is off")
        expectEntry(sink, .notice, "tor.network", "The private switch is on")
        expectEntry(sink, .info, "tor.network", "Starting Tor, as the switch is on")
        expectEntry(sink, .debug, "tor.network", "The private switch didn't change")
        expectEntry(sink, .info, "tor.network", "Stopping Tor, as asked")
        expectEntry(sink, .debug, "tor.route", "Made a Tor session")
        expectNothingPersonal(sink)
    }
}
