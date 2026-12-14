import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitLanguage
import NamusKitTesting
import NamusKitWire
import Testing
@testable import NamusKitRenderer

// Fixtures stay on one line each, so a case reads as the file it stands for.
// swiftlint:disable line_length

/// Remote settings at run time: fetched through the app's backend client as the app shows, applied once verified,
/// kept for the next run, refused when replayed, and back to the defaults once they expire.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteSettingsTests {
    nonisolated static let signer = SigningKey(testSeed: "renderer remote settings")

    static let project = project(refresh: "PT1H")

    /// The project with remote settings fetched again each `refresh`, from an endpoint whose responses hold at most
    /// `maxResponseBytes` when it's given.
    static func project(refresh: String, maxResponseBytes: Int? = nil) -> MiniProject {
        let sizeLimit = maxResponseBytes.map { #", "maxResponseBytes": \#($0)"# } ?? ""
        return MiniProject.home(
            manifest: #"""
            "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
            "settings": "settings"
            """#,
            body: #"{ "type": "Spacer" }"#
        )
        .with("data/config.namus.json", #"{ "namus": "0.1", "kind": "data", "id": "config", "endpoints": { "settings": { "backend": "api", "method": "GET", "path": ["settings"], "response": "string"\#(sizeLimit) } } }"#)
        .with("settings.namus.json", #"{ "namus": "0.1", "kind": "settings", "id": "settings", "values": { "limit": { "type": "integer", "default": 10, "range": [1, 20], "remote": true }, "banner": { "type": "string", "default": "", "maxLength": 1024, "remote": true } }, "remote": { "endpoint": "config.settings", "signedBy": "\#(signer.verifyingKey.base64URLEncodedString())", "refresh": "\#(refresh)" } }"#)
    }

    /// The signed envelope of `limit`, and of `banner` when it's given, at `sequence`, valid until `expires`.
    static func envelope(
        limit: Int,
        banner: String? = nil,
        sequence: Int = 1,
        expires: String = "2026-01-01T02:00:00Z"
    ) throws -> Data {
        let bannerValue = banner.map { #""banner":"\#($0)","# } ?? ""
        let payload = #"{"app":"test","expires":"\#(expires)","sequence":\#(sequence),"values":{\#(bannerValue)"limit":\#(limit)}}"#
        let signature = try signer.signature(for: Data(payload.utf8))
        return try CanonicalJSONEncoder().encode(JSONValue.object([
            "payload": .string(payload), "signature": .string(signature.base64URLEncodedString())
        ]))
    }

    func start(_ backends: ScriptedBackends, kept: InMemoryKeyValueStore = InMemoryKeyValueStore()) async throws -> TestRun {
        try await TestRun.start(Self.project, keptState: kept, keptStateKey: "app.state") { $0.backends = backends }
    }

    func limit(_ run: TestRun) -> Value? {
        run.runtime.settings[member: "limit"]
    }

    /// A payload is held to its endpoint's own `maxResponseBytes`, which may be below the size the verifier allows
    /// any payload: one a byte longer is refused as too large and the defaults stay; one exactly that long is applied.
    @Test(arguments: [(-1, false), (0, true)])
    func aPayloadIsHeldToItsEndpointsOwnSizeLimit(_ slack: Int, isApplied: Bool) async throws {
        let envelope = try Self.envelope(limit: 5, banner: String(repeating: "a", count: 1_000))
        let backends = ScriptedBackends(answers: ["config.settings": envelope])
        let project = Self.project(refresh: "PT1H", maxResponseBytes: envelope.count + slack)
        let run = try await TestRun.start(project) { $0.backends = backends }
        await run.until(logged: { $0.category == "renderer.settings" && ($0.level == .notice || $0.level == .warning) })
        #expect(limit(run) == .integer(isApplied ? 5 : 10))
        let messages = run.entries("renderer.settings").map(\.message)
        #expect(messages.contains("Refused the fetched remote settings: tooLarge") == !isApplied)
    }

    @Test func verifiedSettingsAreFetchedAsTheAppShowsAndApplied() async throws {
        let backends = ScriptedBackends(answers: ["config.settings": try Self.envelope(limit: 5)])
        let run = try await start(backends)
        await run.until { limit(run) == .integer(5) }
        let request = try #require(backends.requests.first)
        #expect(request.path.description == "settings" && request.query.isEmpty)
        #expect(request.method == .get && request.body == nil && !request.isWrite)
        #expect(run.entries("renderer.settings").contains { $0.level == .notice && $0.message.hasPrefix("Applied 1 remote setting(s)") })
    }

    @Test func settingsGoBackToTheirDefaultsOnceTheyExpire() async throws {
        let backends = ScriptedBackends(answers: ["config.settings": try Self.envelope(limit: 5)])
        let run = try await start(backends)
        await run.until { limit(run) == .integer(5) }
        run.clock.advance(by: .seconds(2 * 3_600))
        await run.until { limit(run) == .integer(10) }
    }

    /// The accepted payload is kept under its own key, which a wipe leaves: the next run applies it before any fetch,
    /// and refuses an older one.
    @Test func theAcceptedPayloadIsKeptAndAnOlderOneIsRefused() async throws {
        let kept = InMemoryKeyValueStore()
        let first = try await start(ScriptedBackends(answers: ["config.settings": try Self.envelope(limit: 5, sequence: 2)]), kept: kept)
        await first.until { limit(first) == .integer(5) }
        first.hosted.eraseKeptState()
        #expect(kept.load("app.state.settings") != nil)

        let older = ScriptedBackends(answers: ["config.settings": try Self.envelope(limit: 7, sequence: 1)])
        let second = try await start(older, kept: kept)
        #expect(limit(second) == .integer(5))
        await second.runtime.remoteSettings?.fetch()
        #expect(limit(second) == .integer(5))
        #expect(second.runtime.remoteSettings?.sequence == 2)
        #expect(second.entries("renderer.settings").contains { $0.level == .warning && $0.message == "Refused the fetched remote settings: replayed" })
    }

    @Test func withNoBackendClientEverySettingKeepsItsDefault() async throws {
        let run = try await TestRun.start(Self.project)
        #expect(limit(run) == .integer(10))
    }

    // MARK: When fetches go

    /// Settings are fetched again once their `refresh` has passed since the last fetch ended.
    @Test func settingsAreFetchedAgainAfterTheirRefresh() async throws {
        let backends = ScriptedBackends(answers: ["config.settings": try Self.envelope(limit: 5)])
        let run = try await start(backends)
        // Applied, the first fetch has ended, so the next is due one refresh after it.
        await run.until { limit(run) == .integer(5) }
        run.clock.advance(by: .seconds(3_600))
        await backends.waitForRequests(to: "config.settings", count: 2)
    }

    /// Stopped while the app doesn't show, the settings leave nothing on the clock that could fetch them, however far
    /// it moves.
    @Test func stoppedSettingsLeaveNoFetchWaiting() async throws {
        let app = try await TestLoader.load(Self.project.contents, adapters: try TestRegistrations.adapters())
        let clock = ManualClock()
        let sink = InMemoryLogSink()
        let signal = LogSignal()
        let backends = ScriptedBackends(answers: [:])
        let made = RemoteSettings(
            app: app,
            client: backends,
            store: nil,
            storeKey: nil,
            stopwatch: Stopwatch(clock),
            startDate: TestRun.startDate,
            limits: .standard,
            log: TestRun.log(sink, signal: signal),
            randomUnit: { 0 },
            apply: { _ in }
        )
        let settings = try #require(made)
        settings.start()
        // The first fetch failed: its warning is written as it ends, so the one sleep that follows is the wait to retry.
        await signal.wait(for: { $0.level == .warning }, in: sink)
        await clock.waitForSleepers(count: 1)

        settings.stop()
        #expect(clock.sleeperCount == 0)
        clock.advance(by: .seconds(24 * 3_600))
        #expect(backends.requests.count == 1)
    }

    /// A `refresh` shorter than the limits' minimum, here a minute, is held to that minimum, and a client that fails
    /// at once is tried again after a wait that doubles from 30 seconds up to it: a bounded number of fetches, never a
    /// busy loop. Jitter takes up to half of each wait away by the random number the settings are given, 0 keeping all
    /// of it and 1 taking half, so devices whose fetches failed together don't all fetch again together. (A `refresh`
    /// of no time doesn't get this far: the validator refuses it.)
    @Test(arguments: zip([0.0, 1.0], [[30, 60, 120, 240, 480, 900, 900, 900], [15, 30, 60, 120, 240, 450, 450, 450]]))
    func aFailingFetchIsTriedAgainAfterAGrowingJitteredWaitAndAShortRefreshIsHeldToTheMinimum(
        randomUnit: Double,
        seconds: [Int]
    ) async throws {
        let app = try await TestLoader.load(Self.project(refresh: "PT1M").contents, adapters: try TestRegistrations.adapters())
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        let made = RemoteSettings(
            app: app,
            client: ScriptedBackends(answers: [:]),
            store: nil,
            storeKey: nil,
            stopwatch: stopwatch,
            startDate: TestRun.startDate,
            limits: .standard,
            log: .disabled,
            randomUnit: { randomUnit },
            apply: { _ in }
        )
        let settings = try #require(made)
        var waits: [Duration] = []
        for _ in 0..<8 {
            await settings.fetch()
            waits.append(settings.nextFetch - stopwatch.elapsed)
        }
        #expect(waits == seconds.map { Duration.seconds($0) })
    }

    /// A fetch cut short as the app stops showing is tried again as soon as it shows again, not a whole refresh later.
    @Test func aFetchCutShortIsTriedAgainOnTheNextStart() async throws {
        let backends = ScriptedBackends(answers: ["config.settings": try Self.envelope(limit: 5)], holding: ["config.settings"])
        let run = try await start(backends)
        await backends.waitForRequests(to: "config.settings", count: 1)
        run.runtime.stop()
        run.runtime.start()
        await backends.waitForRequests(to: "config.settings", count: 2)
        backends.release()
    }
}
