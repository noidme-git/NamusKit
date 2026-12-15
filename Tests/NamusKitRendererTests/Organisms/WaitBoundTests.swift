import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// Every wait a run makes has a bound. Work outside the app ends at its own time limit on the app's clock: the action's
/// `catch` reads `failed`, its `finally` runs, its node takes the next tap, and a capability that runs one call at a
/// time frees its slot once its cancelled call ends. A wait on the person's own answer has no time limit: however long
/// the clock runs, it ends when they answer, or at once when its screen leaves, even when what shows the question
/// ignores its cancellation, as the system's prompts and sheets do.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct WaitBoundTests {
    /// A button for each kind of wait, in order, on a screen pushed over home. Each sets `app.busy` as it starts and
    /// clears it in its `finally`, and writes how its wait ended to `app.outcome`: `done`, or the `error.kind` its
    /// `catch` reads. The last two take their own screen away first, by going back or by dismissing it.
    enum Effect: Int, CaseIterable {
        case work, purchase, send, fetch, reload, scan, openInApp, askPermission, share, openOutside, pay, keep
        case backThenPay, dismissThenPay

        /// The effect's members, besides its `then`, `catch` and `finally`.
        var members: String {
            switch self {
            case .work: #""do": "work.run""#
            case .purchase: #""do": "purchase.buy""#
            case .send: #""do": "api.send", "endpoint": "wait.save""#
            case .fetch: #""do": "api.send", "endpoint": "wait.fetch""#
            case .reload: #""do": "data.reload", "source": "items""#
            case .scan: #""do": "camera.scan""#
            case .openInApp: #""do": "link.open", "link": "order", "with": { "orderID": "o-1" }"#
            case .askPermission: #""do": "permission.request", "permission": "microphone""#
            case .share: #""do": "share.show", "text": { "string": "home.title" }"#
            case .openOutside: #""do": "link.open", "link": "help", "with": { "articleID": "a-1" }"#
            case .pay, .backThenPay, .dismissThenPay: #""do": "checkout.pay""#
            case .keep: #""do": "draft.keep""#
            }
        }

        /// What the list does before the effect: nothing, or take its own screen off every stack.
        var before: String {
            switch self {
            case .backThenPay: #"{ "do": "navigate.back" }, "#
            case .dismissThenPay: #"{ "do": "navigate.dismiss" }, "#
            default: ""
            }
        }

        /// The list that sets `app.busy`, takes the effect with its `then`, `catch` and `finally`, and clears it.
        @MainActor var list: String {
            #"[ { "do": "state.set", "path": "app.busy", "value": true }, \#(before){ \#(members), "then": [ { "do": "state.set", "path": "app.outcome", "value": "done" } ], "catch": [ { "do": "state.set", "path": "app.outcome", "value": { "=": "\#(SystemFixture.kind)" } } ], "finally": [ { "do": "state.set", "path": "app.busy", "value": false } ] } ]"#
        }
    }

    static let buttons = Effect.allCases.map { effect in
        #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": \#(effect.list) } }"#
    }

    static let project = MiniProject(files: [
        "app.namus.json": MiniProject.manifest(#"""
        "capabilities": ["work.run", "purchase.buy", "camera.scan", "checkout.pay", "draft.keep", "api.send", "link.open", "permission.request", "share.show"],
        "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
        "links": {
          "help": { "url": "https://help.example.com/articles/{articleID}", "params": { "articleID": "id" }, "opens": "browser" },
          "order": { "url": "https://shop.example.com/orders/{orderID}", "params": { "orderID": "id" }, "opens": "inApp" }
        },
        "state": { "outcome": { "type": "string", "initial": "" }, "busy": { "type": "bool", "initial": false } }
        """#),
        "themes/brand.namus.json": MiniProject.theme,
        "data/wait.namus.json": #"{ "namus": "0.1", "kind": "data", "id": "wait", "endpoints": { "save": { "backend": "api", "method": "GET", "path": ["items"], "response": "string", "timeout": "PT3S" }, "fetch": { "backend": "api", "method": "GET", "path": ["items"], "response": "string" } }, "sources": { "items": { "provider": "messages.conversations" } } }"#,
        "screens/home.namus.json": MiniProject.screen("home", body: #"{ "type": "Spacer" }"#),
        "screens/next.namus.json": MiniProject.screen("next", extra: #""data": { "items": { "source": "wait.items" } }, "on": { "disappear": \#(Effect.keep.list) },"#, body: #"{ "type": "VStack", "children": [ \#(buttons.joined(separator: ", ")) ] }"#)
    ])

    /// A run of ``project`` with every seam held open by `held`, the standard capability timeout at 5 seconds, the
    /// load time at 7 and a run's time of `timePerRun`, on its screen pushed over home, or presented over it, and that
    /// screen's buttons. Only the clock's tick sleeps on the clock yet.
    static func start(_ held: Held, presented: Bool = false, timePerRun: Duration = RendererLimits.standard.timePerRun) async throws -> (TestRun, ScreenSession, [ResolvedNode]) {
        var limits = RendererLimits.standard
        limits.capabilityTimeout = .seconds(5)
        limits.loadTimeout = .seconds(7)
        limits.timePerRun = timePerRun
        let allowed: Set<QualifiedName> = ["work.run", "purchase.buy", "camera.scan", "checkout.pay", "draft.keep", "api.send", "link.open", "permission.request", "share.show"]
        let run = try await TestRun.start(project, allowing: allowed, limits: limits, configure: { configuration in
            configuration.data = held.data
            configuration.backends = held.backends
            configuration.permissions = held.permissions
            configuration.sharing = held.sharing
            configuration.inAppLinks = held.links
        }, adding: { registry in
            registry.add(NamusKitLanguage.Capability("work.run", effects: [.storage]) { _ in try await held.work.call() })
            registry.add(NamusKitLanguage.Capability("purchase.buy", effects: [.money], timeout: .after(.seconds(2))) { _ in try await held.purchase.call() })
            registry.add(NamusKitLanguage.Capability("camera.scan", effects: [.camera], permission: .camera) { _ in .null })
            registry.add(NamusKitLanguage.Capability("checkout.pay", effects: [.money], timeout: .never) { _ in try await held.personsWork.call() })
            registry.add(NamusKitLanguage.Capability("draft.keep", effects: [.storage], trigger: .anyEvent, exclusivity: .exclusive, timeout: .never) { _ in try await held.draft.call() })
        })
        run.runtime.openOutside = { _ in (try? await held.outside.call()) ?? false }
        let next = ScreenInstance(screen: "next")
        #expect(presented ? run.runtime.navigation.present(next, style: .sheet) : run.runtime.navigation.push(next))
        let session = try await run.top()
        await run.clock.waitForSleepers(count: 1)
        #expect(run.clock.sleeperCount == 1)
        let buttons = try Effect.allCases.map { try #require(try run.resolve(["children", String($0.rawValue)], in: session)).0 }
        return (run, session, buttons)
    }

    /// Goes back from the pushed screen, letting its session go, as a back button does.
    func goBack(_ run: TestRun) {
        #expect(run.runtime.navigation.back())
        run.runtime.releaseSessions()
    }

    func appState(_ run: TestRun, _ name: Identifier) -> Value? {
        run.runtime.appState.value(of: name)
    }

    // MARK: Work outside the app

    /// Work outside the app, each held to a time limit of its own by the limits ``start(_:)`` sets.
    enum Outside: CaseIterable, CustomTestStringConvertible {
        /// A registered capability that states no timeout: the standard one.
        case capability
        /// A capability that runs one call at a time, with a timeout of its own, whose call ends once it's cancelled.
        case exclusiveCapability
        /// `api.send` to an endpoint with a `timeout` of its own.
        case endpoint
        /// `api.send` to an endpoint that states no `timeout`: the standard one.
        case standardEndpoint
        /// `data.reload` of a source: the load time.
        case reload
        /// The status of a capability's permission, which the system never gives: the standard time.
        case permissionStatus
        /// A link into the app that no route answers: the standard time.
        case inAppLink

        var testDescription: String { "\(self)" }

        var effect: Effect {
            switch self {
            case .capability: .work
            case .exclusiveCapability: .purchase
            case .endpoint: .send
            case .standardEndpoint: .fetch
            case .reload: .reload
            case .permissionStatus: .scan
            case .inAppLink: .openInApp
            }
        }

        var limit: Duration {
            switch self {
            case .capability, .standardEndpoint, .permissionStatus, .inAppLink: .seconds(5)
            case .exclusiveCapability: .seconds(2)
            case .endpoint: .seconds(3)
            case .reload: .seconds(7)
            }
        }

        /// The line the work's failure writes, at error, and its category.
        var failure: (category: String, message: String) {
            switch self {
            case .capability: ("renderer.actions", "work.run failed: it didn't end within 5.0 seconds")
            case .exclusiveCapability: ("renderer.actions", "purchase.buy failed: it didn't end within 2.0 seconds")
            case .endpoint: ("renderer.actions", "api.send failed: wait.save didn't answer within 3.0 seconds")
            case .standardEndpoint: ("renderer.actions", "api.send failed: wait.fetch didn't answer within 5.0 seconds")
            case .reload: ("renderer.data", "Source items failed to reload: it didn't end within 7.0 seconds")
            case .permissionStatus: ("renderer.actions", "camera.scan failed: the camera permission's status didn't come within 5.0 seconds")
            case .inAppLink: ("renderer.actions", "link.open failed: no route opened the link order within 5.0 seconds")
            }
        }

        /// Returns once `count` calls of the work have come to its seam.
        func waitForCalls(_ count: Int, in held: Held) async {
            switch self {
            case .capability: await held.work.waitForArrivals(count)
            case .exclusiveCapability: await held.purchase.waitForArrivals(count)
            case .endpoint, .standardEndpoint: await held.backends.calls.waitForArrivals(count)
            case .reload: await held.data.reloads.waitForArrivals(count)
            case .permissionStatus: await held.permissions.statuses.waitForArrivals(count)
            case .inAppLink: await held.links.opens.waitForArrivals(count)
            }
        }
    }

    /// Work that never answers ends at its own time limit, not before: its `catch` reads `failed`, its `finally` runs,
    /// the screen shows no notice, the failure is logged by its limit, and its node takes the next tap, which waits
    /// for the same limit again. A capability that runs one call at a time frees its slot once its cancelled call
    /// ends, so the next call runs instead of being refused as busy.
    @Test(arguments: Outside.allCases)
    func workOutsideTheAppEndsAtItsTimeLimit(_ wait: Outside) async throws {
        let held = Held()
        defer { held.release() }
        let (run, session, buttons) = try await Self.start(held)
        let button = buttons[wait.effect.rawValue]
        let first = try #require(run.start("tap", on: button, in: session))
        await wait.waitForCalls(1, in: held)
        await run.clock.waitForSleepers(count: 2)
        #expect(run.clock.nextDeadline?.offset == wait.limit)
        #expect(appState(run, "busy") == .bool(true))

        run.clock.advance(by: wait.limit)
        #expect(await run.ended(first))
        #expect(appState(run, "outcome") == .string("failed"))
        #expect(appState(run, "busy") == .bool(false))
        #expect(session.notice == nil)
        #expect(session.pendingLink == nil)
        #expect(run.entries(wait.failure.category).contains { $0.level == .error && $0.message == wait.failure.message })
        if wait == .exclusiveCapability {
            // The cancelled call frees its slot as it ends, before its end is noted.
            await run.until(logged: { $0.message.hasPrefix("purchase.buy ended after its timeout") })
            #expect(run.runtime.runner.runningExclusive.isEmpty)
        }

        run.runtime.appState.set(.string(""), at: "outcome")
        let second = try #require(run.start("tap", on: button, in: session))
        await wait.waitForCalls(2, in: held)
        await run.clock.waitForSleepers(count: 2)
        run.clock.advance(by: wait.limit)
        #expect(await run.ended(second))
        #expect(appState(run, "outcome") == .string("failed"))
    }

    // MARK: Waits on the person

    /// A wait on the person's own answer.
    enum OnThePerson: CaseIterable, CustomTestStringConvertible {
        /// The system's prompt for a permission, which `permission.request` shows.
        case permissionPrompt
        /// The share sheet.
        case shareSheet
        /// The renderer's own question before a link leaves the app.
        case linkQuestion
        /// The system opening a link outside the app once the person said yes, which may ask them again.
        case openingOutside
        /// A capability that waits on the person, such as a purchase whose system sheet they're reading, so it
        /// states no timeout.
        case personsCapability

        var testDescription: String { "\(self)" }

        var effect: Effect {
            switch self {
            case .permissionPrompt: .askPermission
            case .shareSheet: .share
            case .linkQuestion, .openingOutside: .openOutside
            case .personsCapability: .pay
            }
        }

        /// The line, at info, the wait writes when its screen leaves.
        var cancelled: String {
            switch self {
            case .permissionPrompt: "permission.request was cancelled: its screen has gone"
            case .shareSheet: "share.show was cancelled: its screen has gone"
            case .linkQuestion: "link.open was cancelled"
            case .openingOutside: "link.open was cancelled: its screen has gone"
            case .personsCapability: "checkout.pay was cancelled"
            }
        }
    }

    /// Taps the button of `wait`, and returns its list's task once the wait shows to the person.
    func reach(_ wait: OnThePerson, _ run: TestRun, _ session: ScreenSession, _ buttons: [ResolvedNode], _ held: Held) async throws -> Task<Void, Never> {
        let task = try #require(run.start("tap", on: buttons[wait.effect.rawValue], in: session))
        switch wait {
        case .permissionPrompt: await held.permissions.prompts.waitForArrivals(1)
        case .shareSheet: await held.sharing.sheets.waitForArrivals(1)
        case .linkQuestion: await run.until { session.pendingLink != nil }
        case .openingOutside:
            await run.until { session.pendingLink != nil }
            session.answerPendingLink(true)
            await held.outside.waitForArrivals(1)
        case .personsCapability: await held.personsWork.waitForArrivals(1)
        }
        return task
    }

    /// Answers `wait` as a person who says yes: grants, shares, confirms, and the link opens.
    func answer(_ wait: OnThePerson, _ session: ScreenSession, _ held: Held) async {
        switch wait {
        case .permissionPrompt: held.permissions.prompts.answer(.authorized)
        case .shareSheet: held.sharing.sheets.answer(true)
        case .linkQuestion:
            session.answerPendingLink(true)
            await held.outside.waitForArrivals(1)
            held.outside.answer(true)
        case .openingOutside: held.outside.answer(true)
        case .personsCapability: held.personsWork.answer(.null)
        }
    }

    /// The person leaves the screen while the wait shows: it ends at once, though what shows it ignores the
    /// cancellation, and the list ends quietly with it: no `then` or `catch` runs, and the log says why it ended.
    @Test(arguments: OnThePerson.allCases)
    func aWaitOnThePersonEndsWhenItsScreenLeaves(_ wait: OnThePerson) async throws {
        let held = Held()
        defer { held.release() }
        let (run, session, buttons) = try await Self.start(held)
        let task = try await reach(wait, run, session, buttons, held)
        goBack(run)
        #expect(await run.ended(task))
        #expect(appState(run, "outcome") == .string(""))
        #expect(session.pendingLink == nil)
        #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message == wait.cancelled })
    }

    /// An hour passes on the clock, far past every time limit, while the wait shows: no timer cuts it, and once the
    /// person answers, the action goes on as they chose.
    @Test(arguments: OnThePerson.allCases)
    func noTimeLimitCutsAWaitOnThePerson(_ wait: OnThePerson) async throws {
        let held = Held()
        defer { held.release() }
        let (run, session, buttons) = try await Self.start(held)
        let task = try await reach(wait, run, session, buttons, held)
        run.clock.advance(by: .seconds(60 * 60))
        // The clock's tick sleeps again once it has run, after any timer the same move ended.
        await run.clock.waitForSleepers(count: 1)
        await answer(wait, session, held)
        #expect(await run.ended(task))
        #expect(appState(run, "outcome") == .string("done"))
        #expect(appState(run, "busy") == .bool(false))
    }
}

/// The seams of one test, each holding its calls open: the work of four capabilities (one honouring its cancellation),
/// a backend, a data loader, the permissions, the share sheet, the app's links, and the system opening a link outside
/// the app.
final class Held: Sendable {
    let work = HeldCalls<Value>()
    let purchase = HeldCalls<Value>(honoursCancellation: true)
    let personsWork = HeldCalls<Value>()
    let draft = HeldCalls<Value>()
    let backends = HeldBackends()
    let data = HeldDataSources()
    let permissions = HeldPermissions(heldStatuses: [.camera])
    let sharing = HeldSharing()
    let links = HeldLinks()
    let outside = HeldCalls<Bool>()

    /// Answers every call still held, so nothing a test started waits on after it.
    func release() {
        work.answer(.null)
        purchase.answer(.null)
        personsWork.answer(.null)
        draft.answer(.null)
        backends.calls.answer(Data())
        data.reloads.answer(())
        permissions.statuses.answer(.denied)
        permissions.prompts.answer(.denied)
        sharing.sheets.answer(false)
        links.opens.answer(false)
        outside.answer(false)
    }
}
