import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitLanguage
import NamusKitRealtime
import NamusKitRendererTesting
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

// Expectations stay on one line each, so a case reads as the entry it expects.
// swiftlint:disable line_length

/// The run-time bounds and the seams: a run its budget ends, work past its deadline or its cancelled call, kept state
/// saved or too large, sources asked again or refused at the door, remote settings, the network, permissions, sharing,
/// endpoints and the requests `APIBackendClient` sends.
///
/// More types that don't log, and why:
/// - `ValueJSON` and `BackendRequest`'s composition from an endpoint are pure, and so is NamusKitCore's `Deadline`,
///   which the runner and the remote settings hold work to; `ContentDecoder`'s rebuild writes nothing: the code that
///   calls them logs what they decide, a capability that ends after its timeout or after its call was cancelled
///   included.
/// - `ScreenSession` and `SourceCell` hold a screen's state and tasks; the runtime logs each session made, let go and
///   ended, and the runner each list it refuses to start.
/// - `BackendRequest`, `ShareItem` and the seams (`BackendClient`, `PermissionRequester`, `SharePresenter`) are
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
        expectEntry(budget, .warning, "renderer.actions", "Ended a run at actionsPerRun: it took the 11 actions one run may take")
        expectRendererClean(budget)

        var deadlines = RendererLimits.standard
        deadlines.capabilityTimeout = .seconds(1)
        let late = try await TestRun.start(Self.project, allowing: ["note.save"], limits: deadlines)
        let session = try await late.top()
        await late.recorder.hold("note.save")
        let save = try #require(try late.resolve(["children", "1"], in: session)).0
        let task = try #require(late.start("tap", on: save, in: session))
        await late.recorder.waitUntilHeld(1)
        late.clock.advance(by: .seconds(1))
        #expect(await late.ended(task))
        await late.recorder.release()
        expectEntry(late, .error, "renderer.actions", "note.save failed: it didn't end within 1.0 seconds")
        await late.until(logged: { $0.level == .warning && $0.message == "note.save succeeded after its timeout: its result was dropped" })
        expectClean(late)
    }

    /// A call that ends after its caller was cancelled, as when a data wipe ends the run while the call still waits,
    /// is noted at debug: no time limit passed, so nothing is logged as a timeout.
    @Test func workThatEndsAfterItsCallWasCancelledIsNotedAtDebug() async throws {
        let run = try await TestRun.start(Self.project, allowing: ["note.save"])
        let session = try await run.top()
        await run.recorder.hold("note.save")
        let save = try #require(try run.resolve(["children", "1"], in: session)).0
        let task = try #require(run.start("tap", on: save, in: session))
        await run.recorder.waitUntilHeld(1)
        run.hosted.eraseKeptState()
        #expect(await run.ended(task))
        await run.recorder.release()
        await run.until(logged: { $0.message.hasPrefix("note.save succeeded after") || $0.message.hasPrefix("note.save ended after") })
        expectEntry(run, .info, "renderer.actions", "note.save was cancelled")
        expectEntry(run, .debug, "renderer.actions", "note.save ended after its call was cancelled: its result was dropped")
        #expect(!run.sink.entries.contains { $0.message.contains("after its timeout") })
        expectClean(run)
    }

    @Test func theEndOfARunIsLogged() async throws {
        let run = try await TestRun.start(Self.project)
        _ = try await run.top()
        run.runtime.end()
        expectEntry(run, .debug, "renderer", "Ended the run for good: 1 screen(s)")
        expectClean(run)
    }

    @Test func keptStateSavedAndTooLargeIsLogged() async throws {
        let saved = try await TestRun.start(StateFixture.project, keptState: InMemoryKeyValueStore())
        saved.runtime.appState.set(.integer(4), at: "count")
        saved.runtime.stop()
        expectEntry(saved, .debug, "renderer.state", "Kept 1 value(s) of app state: 11 bytes")
        expectClean(saved)

        var limits = RendererLimits.standard
        limits.keptStateBytes = 8
        let tooLarge = try await TestRun.start(StateFixture.project, keptState: InMemoryKeyValueStore(), limits: limits)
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
        #expect(await run.ended(settling))
        await loader.waitForRequests(3)
        loader.send(.loaded(.list([SourceListenerTests.message("m-1", text: "Hello \u{202E}secret")])), on: 2)
        await run.until { session.sources["timeline"]?.state.value == .list([]) }
        loader.send(.loaded(.string("Hello")), on: 2)
        await run.until { session.sources["timeline"]?.state.error == .failed }
        expectEntry(run, .debug, "renderer.data", "Source timeline asked again: its arguments changed")
        expectEntry(run, .warning, "renderer.data", "Source timeline dropped 1 item(s) that don't fit list<MessageRow>")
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

        let failing = try await TestRun.start(RemoteSettingsTests.project) { $0.backends = ScriptedBackends(answers: [:]) }
        await failing.until(logged: { $0.category == "renderer.settings" && $0.level == .warning })
        expectEntry(failing, .warning, "renderer.settings", "Couldn't refresh the remote settings: ScriptedBackends.Unanswered; trying again in 30.0 seconds")
        expectRendererClean(failing)
    }

    /// A kept payload that expired is noted at debug; one refused for any other reason, such as one changed on disk, at
    /// warning.
    @Test func keptRemoteSettingsRefusedAreLoggedByWhy() async throws {
        let kept = InMemoryKeyValueStore()
        kept.save(try RemoteSettingsTests.envelope(limit: 5, expires: "2025-12-31T23:00:00Z"), to: "app.state.settings")
        let expired = try await TestRun.start(RemoteSettingsTests.project, keptState: kept, keptStateKey: "app.state") { $0.backends = ScriptedBackends(answers: [:]) }
        expectEntry(expired, .debug, "renderer.settings", "The kept remote settings expired")

        var tampered = try RemoteSettingsTests.envelope(limit: 5)
        tampered[tampered.count / 2] ^= 0x01
        kept.save(tampered, to: "app.state.settings")
        let refused = try await TestRun.start(RemoteSettingsTests.project, keptState: kept, keptStateKey: "app.state") { $0.backends = ScriptedBackends(answers: [:]) }
        expectEntry(refused, .warning, "renderer.settings", "Refused the kept remote settings: LanguageError")
        expectRendererClean(expired)
        expectRendererClean(refused)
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
        let permissions = ScriptedPermissions(answers: [.camera: .authorized])
        let sharing = ScriptedSharing(shares: true)
        let (run, session, buttons) = try await SystemFixture.screen {
            $0.permissions = permissions
            $0.sharing = sharing
        }
        await run.run("tap", on: buttons[0], in: session)
        await run.run("tap", on: buttons[2], in: session)
        expectEntry(run, .info, "renderer.actions", "Asked for the camera permission")
        expectEntry(run, .info, "renderer.actions", "camera.scan succeeded")
        expectEntry(run, .info, "renderer.actions", "share.show succeeded")
        expectClean(run)

        let failing = ScriptedPermissions(answers: [:], failsToAsk: true)
        let (unasked, unaskedSession, unaskedButtons) = try await SystemFixture.screen { $0.permissions = failing }
        await unasked.run("tap", on: unaskedButtons[0], in: unaskedSession)
        expectEntry(unasked, .error, "renderer.actions", "camera.scan failed: the system couldn't ask for the camera permission")
        expectClean(unasked)

        let (leaving, leavingSession, leavingButtons) = try await SystemFixture.contactsScreen(permissions: ScriptedPermissions(answers: [:]))
        await leaving.run("tap", on: leavingButtons[1], in: leavingSession)
        expectEntry(leaving, .info, "renderer.actions", "contacts.find was cancelled: its screen has gone")
        expectClean(leaving)

        let backends = ScriptedBackends(answers: ["shop.addToCart": Data(#"{"lineCount":1}"#.utf8)])
        let (shop, shopSession, add) = try await SystemFixture.productScreen(backends: backends)
        await shop.run("tap", on: add, in: shopSession)
        expectEntry(shop, .info, "renderer.actions", "api.send succeeded: shop.addToCart")
        expectRendererClean(shop)
    }

    /// `APIBackendClient` notes each request at debug, by endpoint and backend, and a request to a backend it has no
    /// client for at error; never an argument or the body.
    @Test func backendRequestsAreLogged() async throws {
        let sink = InMemoryLogSink()
        let log = TestRun.log(sink)
        let app = try await TestLoader.load(try ExampleProjects.contents("shop"), adapters: try TestRegistrations.adapters())
        let add = try #require(BackendRequest(endpoint: "shop.addToCart", arguments: ["productID": .string("p-1"), "quantity": .integer(1)], in: app))
        let server = StubServer(responses: [try .json(["lineCount": 1])])
        let shop = APIClient(baseURL: server.baseURL, route: server.makeRoute(), timeout: nil, clock: ImmediateClock(), log: log)
        _ = try await APIBackendClient(clients: ["shop": shop], log: log).send(add)
        await #expect(throws: RendererError.noBackendClient("shop")) { try await APIBackendClient(clients: [:], log: log).send(add) }
        let entries = sink.entries.filter { $0.category == "renderer.backends" }.map { "\($0.level) \($0.message)" }
        #expect(entries == ["debug Sending shop.addToCart to shop", "error Couldn't send shop.addToCart: no client sends to shop"])
        for entry in sink.entries {
            for text in personal { #expect(!entry.message.contains(text), "\(entry.message)") }
        }
    }

    /// Work past the standard time, the status of a permission and a link into the app, is logged at error by its
    /// limit, and a wait on the person that its screen ended at info.
    @Test func boundedWaitsAreLogged() async throws {
        let held = Held()
        defer { held.release() }
        let (run, session, buttons) = try await WaitBoundTests.start(held)
        for effect in [WaitBoundTests.Effect.scan, .openInApp] {
            let task = try #require(run.start("tap", on: buttons[effect.rawValue], in: session))
            await run.clock.waitForSleepers(count: 2)
            run.clock.advance(by: .seconds(5))
            #expect(await run.ended(task))
        }
        expectEntry(run, .error, "renderer.actions", "camera.scan failed: the camera permission's status didn't come within 5.0 seconds")
        expectEntry(run, .error, "renderer.actions", "link.open failed: no route opened the link order within 5.0 seconds")
        let share = try #require(run.start("tap", on: buttons[WaitBoundTests.Effect.share.rawValue], in: session))
        await held.sharing.sheets.waitForArrivals(1)
        #expect(run.runtime.navigation.back())
        run.runtime.releaseSessions()
        #expect(await run.ended(share))
        expectEntry(run, .info, "renderer.actions", "share.show was cancelled: its screen has gone")
        expectClean(run)
    }

    /// A run its time ends: the work it cut short, then the run, once.
    @Test func aRunItsTimeEndsIsLogged() async throws {
        let work = HeldCalls<Value>()
        defer { work.answer(.null) }
        let (run, session, buttons) = try await RunBudgetTests().startTimed(work: work, person: HeldCalls())
        let task = try #require(run.start("tap", on: buttons[1], in: session))
        await work.waitForArrivals(1)
        await run.clock.waitForSleepers(count: 2)
        run.clock.advance(by: .seconds(10))
        #expect(await run.ended(task))
        expectEntry(run, .info, "renderer.actions", "work.run was cancelled")
        expectEntry(run, .warning, "renderer.actions", "Ended a run at timePerRun: it took the 10.0 seconds one run may take")
        expectRendererClean(run)
    }
}
