import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRealtime
import NamusKitUI
import Synchronization
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// The renderer's own capabilities run through the seams the app gives: `api.send` through its backend client,
/// `permission.request` and a capability's permission through its permission requester, `share.show` through its
/// share sheet; work that never returns has a deadline; and `env.isOnline` follows the network.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BuiltInTests {
    // MARK: api.send

    @Test func anEndpointCallSendsTheDeclaredRequestAndItsThenReadsTheResponse() async throws {
        let backends = ScriptedBackends(answers: ["shop.addToCart": Data(#"{"lineCount":3,"extra":true}"#.utf8)])
        let (run, session, button) = try await SystemFixture.productScreen(backends: backends)
        await run.run("tap", on: button, in: session)
        #expect(run.runtime.appState.value(of: "cartCount") == .integer(3))
        #expect(session.store.value(of: "showsAdded") == .bool(true))
        #expect(session.store.value(of: "isAdding") == .bool(false))
        let request = try #require(backends.requests.first { $0.endpoint == "shop.addToCart" })
        #expect(request.backend == "shop")
        #expect(request.method == .post)
        #expect(request.path.description == "cart/lines" && request.query.isEmpty)
        #expect(request.body.map { String(decoding: $0, as: UTF8.self) } == #"{"productID":"p-1","quantity":1}"#)
        #expect(request.isWrite && !request.isIdempotent)
        #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message == "api.send succeeded: shop.addToCart" })
    }

    @Test func aResponseThatDoesntFitItsTypeRunsTheCatch() async throws {
        let backends = ScriptedBackends(answers: ["shop.addToCart": Data(#"{"lineCount":"three"}"#.utf8)])
        let (run, session, button) = try await SystemFixture.productScreen(backends: backends)
        await run.run("tap", on: button, in: session)
        #expect(session.alert == "addFailed")
        #expect(run.runtime.appState.value(of: "cartCount") == .integer(0))
    }

    /// A response is held to its endpoint's `maxResponseBytes`, whichever client sent it: one a byte longer is
    /// refused before it's read and the catch runs; one exactly that long is read.
    @Test(arguments: [(1, false), (0, true)])
    func aResponseIsHeldToItsEndpointsSizeLimit(_ excess: Int, isRead: Bool) async throws {
        let limit = 1_024
        let empty = #"{"lineCount":3,"note":""}"#
        let body = Data(#"{"lineCount":3,"note":"\#(String(repeating: "a", count: limit + excess - empty.utf8.count))"}"#.utf8)
        #expect(body.count == limit + excess)
        let backends = ScriptedBackends(answers: ["shop.addToCart": body])
        let (run, session, button) = try await SystemFixture.productScreen(backends: backends, maxResponseBytes: limit)
        await run.run("tap", on: button, in: session)
        #expect(run.runtime.appState.value(of: "cartCount") == .integer(isRead ? 3 : 0))
        #expect((session.alert == "addFailed") == !isRead)
        let request = try #require(backends.requests.first { $0.endpoint == "shop.addToCart" })
        #expect(request.maximumResponseBytes == limit)
    }

    @Test func anEndpointCallWithNoBackendClientIsRefusedAndItsCatchRuns() async throws {
        let (run, session, button) = try await SystemFixture.productScreen(backends: nil)
        await run.run("tap", on: button, in: session)
        #expect(session.alert == "addFailed")
        #expect(run.entries("renderer.actions").contains { $0.message == "Refused api.send: unavailable" })
    }

    /// A backend that never answers: once the deadline passes the call fails, its catch runs, and its node takes the
    /// next tap.
    @Test func anEndpointThatNeverAnswersFailsAtTheDeadline() async throws {
        var limits = RendererLimits.standard
        limits.capabilityTimeout = .seconds(5)
        let backends = ScriptedBackends(answers: [:], holding: ["shop.addToCart"])
        let (run, session, button) = try await SystemFixture.productScreen(backends: backends, limits: limits)
        let task = try #require(run.start("tap", on: button, in: session))
        await backends.waitForRequests(to: "shop.addToCart", count: 1)
        run.clock.advance(by: .seconds(5))
        await task.value
        #expect(session.alert == "addFailed")
        #expect(run.entries("renderer.actions").contains { $0.level == .error && $0.message == "api.send failed: shop.addToCart didn't answer within 5.0 seconds" })
        session.alert = nil
        let again = try #require(run.start("tap", on: button, in: session))
        await backends.waitForRequests(to: "shop.addToCart", count: 2)
        backends.release()
        await again.value
    }

    // MARK: Timeouts

    /// An exclusive capability that never returns: at its timeout the call fails and its node takes the next tap, but
    /// the one-at-a-time slot stays held while the first call still runs, so the second tap is refused as busy. Once
    /// the first call really ends, late, its result is dropped and noted, and the slot is free.
    @Test func aCapabilityPastItsTimeoutFreesItsNodeButHoldsItsSlotUntilItEnds() async throws {
        var limits = RendererLimits.standard
        limits.capabilityTimeout = .seconds(2)
        let (run, session, buttons) = try await ActionsFixture.start(limits: limits)
        await run.recorder.hold("message.send")
        let first = try #require(run.start("tap", on: buttons[0], in: session))
        await run.recorder.waitUntilHeld(1)
        run.clock.advance(by: .seconds(2))
        await first.value
        #expect(session.store.value(of: "outcome") == .string("caught"))
        #expect(run.runtime.runner.runningExclusive == ["message.send"])

        session.store.set(.string(""), at: "outcome")
        let second = try #require(run.start("tap", on: buttons[0], in: session))
        await second.value
        #expect(session.store.value(of: "outcome") == .string("caught"))
        #expect(await run.recorder.calls.count == 1)
        #expect(run.entries("renderer.actions").contains { $0.level == .warning && $0.message == "Refused message.send: busy" })

        await run.recorder.release()
        await run.until(logged: { $0.category == "renderer.actions" && $0.level == .warning && $0.message == "message.send succeeded after its timeout: its result was dropped" })
        // The call frees its slot as it ends, before its late result is noted.
        #expect(run.runtime.runner.runningExclusive.isEmpty)
    }

    /// A capability takes the limits' standard timeout unless its registration states a time of its own, or none.
    @Test(arguments: [
        (NamusKitLanguage.Capability.Timeout.standard, Duration?.some(.seconds(30))),
        (.after(.seconds(600)), .seconds(600)),
        (.never, nil)
    ])
    func aCapabilitysTimeoutIsTheOneItStatesOrTheStandardOne(_ stated: NamusKitLanguage.Capability.Timeout, limit: Duration?) {
        var limits = RendererLimits.standard
        limits.capabilityTimeout = .seconds(30)
        let capability = NamusKitLanguage.Capability("report.export", effects: [.storage], timeout: stated) { _ in .null }
        #expect(limits.timeout(for: capability) == limit)
    }

    /// A capability that states its own timeout fails at it, not at the standard one, and a result it gives after is
    /// dropped and noted as after any timeout.
    @Test func aCapabilityFailsAtTheTimeoutItStates() async throws {
        let gate = CapabilityRecorder()
        let (run, session, button) = try await TimeoutFixture.screen("report.export", effects: [.storage], timeout: .after(.seconds(2)), gate: gate)
        await gate.hold("report.export")
        let task = try #require(run.start("tap", on: button, in: session))
        await gate.waitUntilHeld(1)
        run.clock.advance(by: .seconds(2))
        await task.value
        #expect(session.store.value(of: "outcome") == .string("caught"))
        #expect(run.entries("renderer.actions").contains { $0.level == .error && $0.message == "report.export failed: it didn't end within 2.0 seconds" })
        await gate.release()
        await run.until(logged: { $0.category == "renderer.actions" && $0.level == .warning && $0.message == "report.export succeeded after its timeout: its result was dropped" })
    }

    /// A capability may hold its own work to a limit with Core's `Deadline`, which throws its `Ending` when that limit
    /// passes. That is the capability's own failure, not the renderer's timeout, which hasn't passed: the call fails,
    /// and the log names the error, never a timeout of the renderer's.
    @Test(arguments: [NamusKitLanguage.Capability.Timeout.after(.seconds(60)), .never])
    func anEndingTheCapabilityThrowsItselfIsItsOwnFailure(_ timeout: NamusKitLanguage.Capability.Timeout) async throws {
        let gate = CapabilityRecorder()
        await gate.fail("report.export", with: Deadline.Ending.timedOut)
        let (run, session, button) = try await TimeoutFixture.screen("report.export", effects: [.storage], timeout: timeout, gate: gate)
        await run.run("tap", on: button, in: session)
        #expect(session.store.value(of: "outcome") == .string("caught"))
        let failures = run.entries("renderer.actions").filter { $0.message.hasPrefix("report.export failed") }
        #expect(failures.map(\.message) == ["report.export failed: Deadline.Ending.timedOut"])
        #expect(failures.map(\.level) == [.error])
    }

    /// A capability that waits on the person, such as a purchase whose system sheet they're reading, states no
    /// timeout: however long the clock runs on, the call ends only as the work ends or as it's cancelled.
    @Test func aCapabilityThatStatesNoTimeoutRunsUntilItEnds() async throws {
        var limits = RendererLimits.standard
        limits.capabilityTimeout = .seconds(5)
        let gate = CapabilityRecorder()
        let (run, session, button) = try await TimeoutFixture.screen("checkout.pay", effects: [.money], timeout: .never, limits: limits, gate: gate)
        await gate.hold("checkout.pay")
        let task = try #require(run.start("tap", on: button, in: session))
        await gate.waitUntilHeld(1)
        run.clock.advance(by: .seconds(60 * 60))
        await gate.release()
        await task.value
        #expect(session.store.value(of: "outcome") == .string("ended"))
        #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message == "checkout.pay succeeded" })
        #expect(!run.entries("renderer.actions").contains { $0.message.hasPrefix("checkout.pay failed") })
    }

    // MARK: Permissions and sharing

    @Test func aCapabilityNeedingAPermissionAsksFromAPersonsActionAndRunsOnceGranted() async throws {
        let permissions = ScriptedPermissions(answers: [.camera: .authorized])
        let (run, session, buttons) = try await SystemFixture.screen { $0.permissions = permissions }
        await run.run("tap", on: buttons[0], in: session)
        #expect(session.store.value(of: "outcome") == .string("scanned"))
        #expect(permissions.asked == [.camera])
    }

    @Test func aDeclinedPermissionRefusesTheCapabilityWithItsOwnKind() async throws {
        let permissions = ScriptedPermissions(answers: [.camera: .denied])
        let (run, session, buttons) = try await SystemFixture.screen { $0.permissions = permissions }
        await run.run("tap", on: buttons[0], in: session)
        #expect(session.store.value(of: "outcome") == .string("permissionDenied"))
        #expect(run.entries("renderer.actions").contains { $0.level == .warning && $0.message == "Refused camera.scan: permissionDenied" })
    }

    @Test func aPermissionIsNeverAskedForWithoutAPersonsAction() async throws {
        let permissions = ScriptedPermissions(answers: [.camera: .authorized])
        let (run, session, buttons) = try await SystemFixture.screen { $0.permissions = permissions }
        await run.run("tap", on: buttons[0], in: session, isUserAction: false)
        #expect(permissions.asked.isEmpty)
        #expect(session.store.value(of: "outcome") == .string("refused"))
    }

    @Test func aPermissionRequestSucceedsOnceGrantedAndIsUnavailableWithNoRequester() async throws {
        let permissions = ScriptedPermissions(statuses: [.camera: .authorized], answers: [:])
        let (granted, grantedSession, grantedButtons) = try await SystemFixture.screen { $0.permissions = permissions }
        await granted.run("tap", on: grantedButtons[1], in: grantedSession)
        #expect(grantedSession.store.value(of: "outcome") == .string("granted"))
        #expect(permissions.asked.isEmpty)

        let (none, noneSession, noneButtons) = try await SystemFixture.screen { _ in }
        await none.run("tap", on: noneButtons[1], in: noneSession)
        #expect(noneSession.store.value(of: "outcome") == .string("refused"))
        #expect(none.entries("renderer.actions").contains { $0.message == "Refused permission.request: unavailable" })
    }

    /// How a permission was refused decides what a tap with no `catch` shows. Declined at the prompt the tap showed, the
    /// person chose it, so nothing is, as when they cancel. Refused before any prompt, as one declined before or one
    /// Screen Time doesn't allow, the screen says the action isn't available, so the tap never ends in silence. A `catch`
    /// reads `permissionDenied` in every case. Button 0 scans with the camera, button 1 asks for the camera.
    @Test(arguments: [
        (PermissionStatus.restricted, PermissionStatus?.none, 0, Notice?.some(.unavailable)),
        (PermissionStatus.restricted, PermissionStatus?.none, 1, Notice?.some(.unavailable)),
        (PermissionStatus.denied, PermissionStatus?.none, 0, Notice?.some(.unavailable)),
        (PermissionStatus.denied, PermissionStatus?.none, 1, Notice?.some(.unavailable)),
        (PermissionStatus.notDetermined, PermissionStatus?.some(.denied), 0, Notice?.none),
        (PermissionStatus.notDetermined, PermissionStatus?.some(.denied), 1, Notice?.none)
    ])
    func onlyAPermissionDeclinedAtItsPromptEndsATapSilently(_ status: PermissionStatus, answer: PermissionStatus?, button: Int, notice: Notice?) async throws {
        let answers = answer.map { [SystemPermission.camera: $0] } ?? [:]
        let permissions = ScriptedPermissions(statuses: [.camera: status], answers: answers)
        let (uncaught, uncaughtSession, uncaughtButtons) = try await SystemFixture.screen(SystemFixture.uncaughtProject) { $0.permissions = permissions }
        await uncaught.run("tap", on: uncaughtButtons[button], in: uncaughtSession)
        #expect(uncaughtSession.notice == notice)
        #expect(permissions.asked == (status == .notDetermined ? [.camera] : []))

        let caughtPermissions = ScriptedPermissions(statuses: [.camera: status], answers: answers)
        let (caught, caughtSession, caughtButtons) = try await SystemFixture.screen { $0.permissions = caughtPermissions }
        await caught.run("tap", on: caughtButtons[button], in: caughtSession)
        #expect(caughtSession.store.value(of: "outcome") == .string("permissionDenied"))
    }

    /// `limited` grants a permission as `authorized` does; `denied` and `restricted` refuse it without asking, as the
    /// system won't ask again; a system that couldn't ask fails the action.
    @Test(arguments: [
        (PermissionStatus.limited, "scanned", false),
        (PermissionStatus.denied, "permissionDenied", false),
        (PermissionStatus.restricted, "permissionDenied", false),
        (PermissionStatus.notDetermined, "failed", true)
    ])
    func aPermissionsStatusDecidesTheCall(_ status: PermissionStatus, outcome: String, asks: Bool) async throws {
        let permissions = ScriptedPermissions(statuses: [.camera: status], answers: [:], failsToAsk: status == .notDetermined)
        let (run, session, buttons) = try await SystemFixture.screen { $0.permissions = permissions }
        await run.run("tap", on: buttons[0], in: session)
        #expect(session.store.value(of: "outcome") == .string(outcome))
        #expect(permissions.asked == (asks ? [.camera] : []))
    }

    /// A permission never asked for isn't one the person declined. From an event no person started it refuses the
    /// call as `notUserAction`, and in a list running as its screen leaves the call is cancelled, each without asking;
    /// only a permission the person declined refuses it as `permissionDenied`.
    @Test(arguments: [
        (PermissionStatus.notDetermined, 0, false, "refused", "Refused contacts.find: notUserAction"),
        (PermissionStatus.notDetermined, 1, true, "cancelled", "contacts.find was cancelled: its screen has gone"),
        (PermissionStatus.denied, 0, false, "permissionDenied", "Refused contacts.find: permissionDenied")
    ])
    func aPermissionNeverAskedForIsntTakenAsDeclined(_ status: PermissionStatus, button: Int, isUserAction: Bool, outcome: String, logged: String) async throws {
        let permissions = ScriptedPermissions(statuses: [.contacts: status], answers: [.contacts: .authorized])
        let (run, session, buttons) = try await SystemFixture.contactsScreen(permissions: permissions)
        await run.run("tap", on: buttons[button], in: session, isUserAction: isUserAction)
        #expect(run.runtime.appState.value(of: "outcome") == .string(outcome))
        #expect(permissions.asked.isEmpty)
        #expect(run.entries("renderer.actions").contains { $0.message == logged })
    }

    @Test func sharingOffersTheWordsOrTheLinkToTheShareSheet() async throws {
        let sharing = ScriptedSharing(shares: true)
        let (run, session, buttons) = try await SystemFixture.screen { $0.sharing = sharing }
        await run.run("tap", on: buttons[2], in: session)
        await run.run("tap", on: buttons[3], in: session)
        #expect(session.store.value(of: "outcome") == .string("shared"))
        #expect(sharing.shared == [.text("Home"), .link(try #require(URL(string: "https://help.example.com/articles/a-1")))])
    }

    @Test func aShareSheetThePersonClosesIsCancelled() async throws {
        let (run, session, buttons) = try await SystemFixture.screen { $0.sharing = ScriptedSharing(shares: false) }
        await run.run("tap", on: buttons[2], in: session)
        #expect(session.store.value(of: "outcome") == .string("cancelled"))
    }

    // MARK: The network

    /// `env.isOnline` is assumed true with no monitor, and until the monitor reports, as the language types it a value
    /// that's always there; then it follows the network, and work that fails while offline fails as `offline`.
    @Test func theNetworksStateIsAssumedOnlineUntilReportedThenFollowed() async throws {
        let assumed = try await TestRun.start(RunBudgetTests.project)
        #expect(assumed.runtime.environment.isOnline)
        #expect(assumed.runtime.environment.record(of: ["isOnline"]) == .record(["isOnline": .bool(true)]))

        let network = ScriptedNetworkMonitor(path: NetworkPath(interface: nil))
        let run = try await TestRun.start(RunBudgetTests.project) { $0.network = network }
        await run.until { run.runtime.environment.isOnline == false }
        #expect(run.runtime.runner.failure() == .offline)
        network.setPath(NetworkPath(interface: .wifi))
        await run.until { run.runtime.environment.isOnline == true }
        #expect(run.runtime.runner.failure() == .failed)
        #expect(run.entries("renderer").contains { $0.level == .notice && $0.message == "The device is online" })
    }

    /// A validated formula reading `env.isOnline` has a value with no monitor, so neither branch is lost.
    @Test func aFormulaReadingIsOnlineResolvesWithNoMonitor() async throws {
        let run = try await TestRun.start(RunBudgetTests.project)
        let context = run.context(nil)
        let formula = try Formula(parsing: "env.isOnline ? 'a' : 'b'")
        #expect(context.evaluate(formula, locals: LocalScope()) == .string("a"))
    }
}
