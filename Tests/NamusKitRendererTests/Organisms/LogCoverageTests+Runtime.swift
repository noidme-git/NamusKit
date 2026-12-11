import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRealtime
import Testing
@testable import NamusKitRenderer

// Expectations stay on one line each, so a case reads as the entry it expects.
// swiftlint:disable line_length

/// The run-time bounds and the seams: a run its budget ends, work past its deadline, kept state saved or too large,
/// sources asked again or refused at the door, remote settings, the network, permissions, sharing and endpoints.
///
/// More types that don't log, and why:
/// - `Deadline`, `ContentBounds`, `ValueJSON` and `BackendRequest`'s composition from an endpoint are pure: the
///   runner, the source listener and the remote settings that call them log what they decide.
/// - `BackendRequest`, `SharedContent` and the seams (`BackendClient`, `PermissionRequester`, `SharePresenter`) are
///   values and protocols; the app's own implementations log under their own kits.
extension LogCoverageTests {
    /// Expects no entry under "renderer" to show personal text. NamusKitLanguage's own entries, from the settings
    /// verifier and the content decoder the renderer calls, are covered by its tests.
    func expectRendererClean(_ run: TestRun, sourceLocation: SourceLocation = #_sourceLocation) {
        for entry in run.sink.entries where entry.category.hasPrefix("renderer") {
            for text in personal + ["c-2", "m-1"] {
                #expect(!entry.message.contains(text), "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }

    @Test func aRunItsBudgetEndsAndWorkPastItsDeadlineAreLogged() async throws {
        var limits = RendererLimits.standard
        limits.actionsPerRun = 11
        let budget = try await TestRun.start(RunBudgetTests.project, limits: limits)
        let budgetSession = try await budget.top()
        await budget.run("tap", on: try #require(try budget.resolve(["children", "0"], in: budgetSession)).0, in: budgetSession)
        expectEntry(budget, .warning, "renderer.actions", "Ended a run: it took the 11 actions one run may take")
        expectRendererClean(budget)

        var deadlines = RendererLimits.standard
        deadlines.capabilityDeadlines["note.save"] = .seconds(1)
        let late = try await TestRun.start(Self.project, allowing: ["note.save"], limits: deadlines)
        let session = try await late.top()
        await late.recorder.hold("note.save")
        let save = try #require(try late.resolve(["children", "1"], in: session)).0
        let task = try #require(late.start("tap", on: save, in: session))
        await late.recorder.waitUntilHeld(1)
        late.clock.advance(by: .seconds(1))
        await task.value
        await late.recorder.release()
        expectEntry(late, .error, "renderer.actions", "note.save failed: it didn't end within 1.0 seconds")
        expectClean(late)
    }

    @Test func keptStateSavedAndTooLargeIsLogged() async throws {
        let saved = try await TestRun.start(StateStoreTests.project, keptState: InMemoryKeyValueStore())
        saved.runtime.appState.set(.integer(4), at: "count")
        saved.runtime.stop()
        expectEntry(saved, .debug, "renderer.state", "Kept 1 value(s) of app state: 11 bytes")
        expectClean(saved)

        var limits = RendererLimits.standard
        limits.keptStateBytes = 8
        let tooLarge = try await TestRun.start(StateStoreTests.project, keptState: InMemoryKeyValueStore(), limits: limits)
        tooLarge.runtime.appState.set(.integer(4), at: "count")
        tooLarge.runtime.stop()
        expectEntry(tooLarge, .error, "renderer.state", "Couldn't keep app state: 11 bytes, past the limit of 8")
        expectClean(tooLarge)
    }

    @Test func sourcesAskedAgainAndRefusedAtTheDoorAreLogged() async throws {
        let loader = ScriptedDataSources()
        let run = try await TestRun.start(SourceListenerTests.project) { $0.data = loader }
        let session = try await run.top()
        let timeline = try #require(session.listeners.first { $0.name == "timeline" })
        let sleeping = run.clock.sleeperCount
        session.store.set(.string("c-2"), at: "conversation")
        await run.clock.waitForSleepers(count: sleeping + 1)
        let settling = try #require(timeline.settling)
        run.clock.advance(by: RendererLimits.standard.sourceArgumentsDelay)
        await settling.value
        await loader.waitForRequests(3)
        loader.send(.loaded(.list([SourceListenerTests.message("m-1", text: "Hello \u{202E}secret")])), on: 2)
        await run.until { session.sources["timeline"]?.state.error == .failed }
        expectEntry(run, .debug, "renderer.data", "Source timeline asked again: its arguments changed")
        expectEntry(run, .warning, "renderer.data", "Source timeline failed: the loader gave a value that doesn't fit")
        expectClean(run)
        expectRendererClean(run)
    }

    @Test func remoteSettingsAreLogged() async throws {
        let backends = ScriptedBackends(answers: ["config.settings": try RemoteSettingsTests.envelope(limit: 5)])
        let run = try await TestRun.start(RemoteSettingsTests.project) { $0.backends = backends }
        await run.until { run.runtime.settings[member: "limit"] == .integer(5) }
        run.clock.advance(by: .seconds(2 * 3_600))
        await run.until { run.runtime.settings[member: "limit"] == .integer(10) }
        expectEntry(run, .debug, "renderer.settings", "Fetching the remote settings")
        expectEntry(run, .notice, "renderer.settings", "Applied 1 remote setting(s), until 2026-01-01T02:00:00Z")
        expectEntry(run, .notice, "renderer.settings", "The remote settings expired: every setting is back to its default")
        expectRendererClean(run)
    }

    @Test func theNetworkIsLogged() async throws {
        let network = ScriptedNetworkMonitor(path: NetworkPath(interface: nil))
        let run = try await TestRun.start(Self.project) { $0.network = network }
        await run.until { run.runtime.environment.isOnline == false }
        network.setPath(NetworkPath(interface: .wifi))
        await run.until { run.runtime.environment.isOnline == true }
        expectEntry(run, .notice, "renderer", "The device is offline")
        expectEntry(run, .notice, "renderer", "The device is online")
        expectClean(run)
    }

    @Test func permissionsSharingAndEndpointsAreLogged() async throws {
        let permissions = ScriptedPermissions(granted: [], answers: [.camera: true])
        let sharing = ScriptedSharing(shares: true)
        let (run, session, buttons) = try await BuiltInTests().systemScreen {
            $0.permissions = permissions
            $0.sharing = sharing
        }
        await run.run("tap", on: buttons[0], in: session)
        await run.run("tap", on: buttons[2], in: session)
        expectEntry(run, .info, "renderer.actions", "Asked for the camera permission")
        expectEntry(run, .info, "renderer.actions", "camera.scan succeeded")
        expectEntry(run, .info, "renderer.actions", "share.show succeeded")
        expectClean(run)

        let backends = ScriptedBackends(answers: ["shop.addToCart": Data(#"{"lineCount":1}"#.utf8)])
        let (shop, shopSession, add) = try await BuiltInTests().productScreen(backends: backends)
        await shop.run("tap", on: add, in: shopSession)
        expectEntry(shop, .info, "renderer.actions", "api.send succeeded: shop.addToCart")
        expectRendererClean(shop)
    }
}
