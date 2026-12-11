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

    static let project = MiniProject.home(
        manifest: #"""
        "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
        "settings": "settings"
        """#,
        body: #"{ "type": "Spacer" }"#
    )
    .with("data/config.namus.json", #"{ "namus": "0.1", "kind": "data", "id": "config", "endpoints": { "settings": { "backend": "api", "method": "GET", "path": ["settings"], "response": "string" } } }"#)
    .with("settings.namus.json", #"{ "namus": "0.1", "kind": "settings", "id": "settings", "values": { "limit": { "type": "integer", "default": 10, "range": [1, 20], "remote": true } }, "remote": { "endpoint": "config.settings", "signedBy": "\#(signer.verifyingKey.base64URLEncodedString())", "refresh": "PT1H" } }"#)

    /// The signed envelope of `limit`, at `sequence`, valid until `expires`.
    static func envelope(limit: Int, sequence: Int = 1, expires: String = "2026-01-01T02:00:00Z") throws -> Data {
        let payload = #"{"app":"test","expires":"\#(expires)","sequence":\#(sequence),"values":{"limit":\#(limit)}}"#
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

    @Test func verifiedSettingsAreFetchedAsTheAppShowsAndApplied() async throws {
        let backends = ScriptedBackends(answers: ["config.settings": try Self.envelope(limit: 5)])
        let run = try await start(backends)
        await run.until { limit(run) == .integer(5) }
        let request = try #require(backends.requests.first)
        #expect(request.url.absoluteString == "https://api.example.com/v1/settings")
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
        #expect(second.entries("renderer.settings").contains { $0.level == .warning && $0.message.hasPrefix("Couldn't refresh the remote settings") })
    }

    @Test func withNoBackendClientEverySettingKeepsItsDefault() async throws {
        let run = try await TestRun.start(Self.project)
        #expect(limit(run) == .integer(10))
    }
}
