import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// Running actions: capabilities checked in order and refused with a reason, triggers a person must start, one list
/// at a time, and the confirmations a link out of the app and an alert ask for.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ActionTests {
    static let manifest = #"""
    "capabilities": ["message.send", "note.save", "link.open"],
    "links": {
      "help": { "url": "https://help.example.com/articles/{articleID}", "params": { "articleID": "id" }, "opens": "browser" },
      "order": { "url": "https://shop.example.com/orders/{orderID}", "params": { "orderID": "id" } }
    }
    """#

    static let state = #"""
    "state": {
      "draft": { "type": "string", "initial": "Hello", "sensitive": true },
      "saved": { "type": "integer", "initial": 0 },
      "outcome": { "type": "string", "initial": "" }
    },
    "actions": {
      "first": [ { "do": "state.set", "path": "screen.outcome", "value": "first" }, { "do": "run", "actions": "second" } ],
      "second": [ { "do": "state.set", "path": "screen.outcome", "value": "second" } ]
    },
    "alerts": {
      "confirmSend": {
        "title": { "string": "home.title" },
        "buttons": [
          { "title": { "string": "common.send" },
            "do": [ { "do": "message.send", "with": { "conversationID": "c-1", "text": { "=": "screen.draft" } } } ] },
          { "title": { "string": "common.cancel" }, "role": "cancel" }
        ]
      }
    },
    """#

    static let body = #"""
    { "type": "VStack", "children": [
      { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
        { "do": "message.send", "with": { "conversationID": "c-1", "text": { "=": "screen.draft" } },
          "then": [ { "do": "state.set", "path": "screen.outcome", "value": "sent" } ],
          "catch": [ { "do": "state.set", "path": "screen.outcome", "value": "caught" } ] } ] } },
      { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
        { "do": "note.save", "with": { "text": "note" },
          "then": [ { "do": "state.set", "path": "screen.saved", "value": { "=": "result" } } ] } ] } },
      { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
        { "do": "link.open", "link": "help", "with": { "articleID": "a-1" },
          "then": [ { "do": "state.set", "path": "screen.outcome", "value": "opened" } ],
          "catch": [ { "do": "state.set", "path": "screen.outcome", "value": "declined" } ] } ] } },
      { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
        { "do": "link.open", "link": "order", "with": { "orderID": "o-1" } } ] } },
      { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
        { "do": "alert.show", "alert": "confirmSend" } ] } },
      { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
        { "do": "message.send", "with": { "conversationID": "c-1", "text": { "=": "screen.draft" } } } ] } },
      { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
        { "do": "run", "actions": "first" } ] } }
    ] }
    """#

    static let project = MiniProject.home(manifest: manifest, extra: state, body: body)
        .adding(words: ["common.send": "Send", "common.cancel": "Cancel"])

    static let everything: Set<QualifiedName> = ["message.send", "note.save", "link.open"]

    /// A run of the project allowing `allowed`, its home screen, and its buttons in order.
    func start(allowing allowed: Set<QualifiedName> = everything, limits: RendererLimits = .standard) async throws
        -> (TestRun, ScreenSession, [ResolvedNode]) {
        let run = try await TestRun.start(Self.project, allowing: allowed, limits: limits)
        let session = try await run.top()
        var buttons: [ResolvedNode] = []
        for index in 0..<7 {
            buttons.append(try #require(try run.resolve(["children", String(index)], in: session)).0)
        }
        return (run, session, buttons)
    }

    func state(_ key: Identifier, in session: ScreenSession) -> Value? {
        session.store.value(of: key)
    }

    // MARK: Capabilities

    @Test func anAllowedCapabilityGetsItsCheckedArgumentsAndRunsItsThen() async throws {
        let (run, session, buttons) = try await start()
        #expect(await run.run("tap", on: buttons[0], in: session))
        #expect(await run.recorder.calls == [
            CapabilityRecorder.Call(
                name: "message.send",
                arguments: ["conversationID": .string("c-1"), "text": .string("Hello")]
            )
        ])
        #expect(state("outcome", in: session) == .string("sent"))
        #expect(session.notice == nil)
    }

    @Test func aCapabilityTheAppDoesntAllowIsRefusedAndItsCatchRuns() async throws {
        let (run, session, buttons) = try await start(allowing: [])
        await run.run("tap", on: buttons[0], in: session)
        #expect(await run.recorder.calls.isEmpty)
        #expect(state("outcome", in: session) == .string("caught"))
        #expect(run.entries("renderer.actions").contains {
            $0.level == .warning && $0.message == "Refused message.send: notAllowed"
        })
    }

    @Test func aRefusalWithNoCatchSaysTheActionIsntAvailable() async throws {
        let (run, session, buttons) = try await start(allowing: [])
        await run.run("tap", on: buttons[5], in: session)
        #expect(session.notice == .unavailable)
    }

    @Test func aFailureWithNoCatchSaysItDidntWork() async throws {
        let (run, session, buttons) = try await start()
        await run.recorder.fail("message.send")
        await run.run("tap", on: buttons[5], in: session)
        #expect(session.notice == .failed)
        #expect(run.entries("renderer.actions").contains { $0.level == .error && $0.message.hasPrefix("message.send failed") })
    }

    @Test func aCapabilityAPersonMustStartIsRefusedFromAnyOtherEvent() async throws {
        let (run, session, buttons) = try await start()
        await run.run("tap", on: buttons[0], in: session, isUserAction: false)
        #expect(await run.recorder.calls.isEmpty)
        #expect(state("outcome", in: session) == .string("caught"))
        #expect(run.entries("renderer.actions").contains { $0.message == "Refused message.send: notUserAction" })
    }

    @Test func aCapabilityItsKitAllowsOnAnyEventRunsWithoutAPerson() async throws {
        let (run, session, buttons) = try await start()
        await run.recorder.returns(.integer(3))
        await run.run("tap", on: buttons[1], in: session, isUserAction: false)
        #expect(await run.recorder.calls.map(\.name) == ["note.save"])
        #expect(state("saved", in: session) == .integer(3))
    }

    @Test func aResultThatDoesntFitItsTypeIsAFailure() async throws {
        let (run, session, buttons) = try await start()
        await run.recorder.returns(.string("three"))
        await run.run("tap", on: buttons[1], in: session)
        #expect(state("saved", in: session) == .integer(0))
        #expect(session.notice == .failed)
    }

    @Test func anExclusiveCapabilityIsBusyWhileACallRuns() async throws {
        let (run, session, buttons) = try await start()
        await run.recorder.hold("message.send")
        let first = try #require(run.start("tap", on: buttons[0], in: session))
        await run.recorder.waitUntilHeld(1)
        await run.run("tap", on: buttons[5], in: session)
        #expect(session.notice == .unavailable)
        #expect(run.entries("renderer.actions").contains { $0.message == "Refused message.send: busy" })
        await run.recorder.release()
        await first.value
        #expect(await run.recorder.calls.count == 1)
    }

    // MARK: Named lists

    @Test func namedListsNestNoDeeperThanTheRunDepth() async throws {
        var limits = RendererLimits.standard
        limits.runDepth = 1
        let (run, session, buttons) = try await start(limits: limits)
        await run.run("tap", on: buttons[6], in: session)
        #expect(state("outcome", in: session) == .string("first"))
        #expect(run.entries("renderer.actions").contains {
            $0.level == .warning && $0.message.hasPrefix("Refused to run second")
        })
    }

    @Test func namedListsWithinTheRunDepthRunInOrder() async throws {
        let (run, session, buttons) = try await start()
        await run.run("tap", on: buttons[6], in: session)
        #expect(state("outcome", in: session) == .string("second"))
    }

    // MARK: One list at a time

    @Test func aSecondTapWhileTheFirstListRunsIsDropped() async throws {
        let (run, session, buttons) = try await start()
        await run.recorder.hold("note.save")
        let first = try #require(run.start("tap", on: buttons[1], in: session))
        #expect(run.start("tap", on: buttons[1], in: session) == nil)
        #expect(run.entries("renderer.actions").contains { $0.level == .debug && $0.message.hasPrefix("Dropped tap") })
        await run.recorder.release()
        await first.value
        #expect(await run.recorder.calls.count == 1)
        #expect(run.start("tap", on: buttons[1], in: session) != nil)
    }

    // MARK: Links

    @Test func aLinkOutOfTheAppOpensOnlyOnceThePersonConfirms() async throws {
        let (run, session, buttons) = try await start()
        let task = try #require(run.start("tap", on: buttons[2], in: session))
        await run.until { session.pendingLink != nil }
        #expect(session.pendingLink?.destination.host == "help.example.com")
        #expect(run.links.outside.isEmpty)
        session.answerPendingLink(true)
        await task.value
        #expect(run.links.outside == [URL(string: "https://help.example.com/articles/a-1")])
        #expect(state("outcome", in: session) == .string("opened"))
    }

    @Test func aLinkThePersonDeclinesStaysClosedAndRunsItsCatch() async throws {
        let (run, session, buttons) = try await start()
        let task = try #require(run.start("tap", on: buttons[2], in: session))
        await run.until { session.pendingLink != nil }
        session.answerPendingLink(false)
        await task.value
        #expect(run.links.outside.isEmpty)
        #expect(state("outcome", in: session) == .string("declined"))
        #expect(session.notice == nil)
    }

    @Test func aLinkIsNeverOfferedWithoutAPersonsAction() async throws {
        let (run, session, buttons) = try await start()
        await run.run("tap", on: buttons[2], in: session, isUserAction: false)
        #expect(session.pendingLink == nil)
        #expect(run.entries("renderer.actions").contains { $0.message == "Refused link.open: notUserAction" })
    }

    @Test func aLinkInTheAppGoesToTheAppsRoutes() async throws {
        let (run, session, buttons) = try await start()
        await run.run("tap", on: buttons[3], in: session)
        #expect(run.links.inside == [URL(string: "https://shop.example.com/orders/o-1")])
        #expect(session.pendingLink == nil)
    }

    @Test func aLinkTheAppsRoutesDontOpenFails() async throws {
        let (run, session, buttons) = try await start()
        run.links.opensInside = false
        await run.run("tap", on: buttons[3], in: session)
        #expect(session.notice == .failed)
    }

    // MARK: Alerts

    @Test func anAlertsOptionRunsAsThePersonsOwnAction() async throws {
        let (run, session, buttons) = try await start()
        await run.run("tap", on: buttons[4], in: session)
        #expect(session.alert == "confirmSend")
        let option = try #require(session.definition?.alerts["confirmSend"]?.options.first)
        let task = try #require(run.runtime.runner.choose(option, in: session))
        #expect(session.alert == nil)
        await task.value
        #expect(await run.recorder.calls.map(\.name) == ["message.send"])
    }

    // MARK: The example's endpoint

    @Test func anEndpointCallIsRefusedInThisVersionAndItsCatchShowsTheAlert() async throws {
        let contents = try ExampleProjects.contents("shop")
        let run = try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            allowing: ["api.send"],
            data: ["shop.product": [.loaded(ShopContent.product())], "shop.products": [.loaded(ShopContent.rows)]]
        )
        let product = ScreenInstance(screen: "product", arguments: ["productID": .string("p-1")])
        #expect(run.runtime.navigation.push(product))
        let session = try await run.top()
        let bar = try #require(session.definition?.bottomBar)
        guard case .component(let button, _) = run.context(session).resolve(
            bar,
            at: JSONPointer(tokens: ["bottomBar"]),
            locals: LocalScope()
        ) else {
            Issue.record("The add button isn't drawn")
            return
        }
        await run.run("tap", on: button, in: session)
        #expect(session.alert == "addFailed")
        #expect(session.store.value(of: "isAdding") == .bool(false))
        #expect(run.entries("renderer.actions").contains { $0.message == "Refused api.send: unavailable" })
    }
}

/// The validator proves where sensitive values go, field by field; the renderer's coarser sense of sensitive,
/// which marks a whole row of a list with any sensitive field, decides only how values are drawn and never turns
/// away an argument the validator accepted.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SensitiveArgumentTests {
    @Test func aRowsIDReachesTheNextScreensCapabilityThoughTheRowHoldsSensitiveFields() async throws {
        let contents = try ExampleProjects.contents("chat")
        let run = try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            allowing: ["conversation.markRead"],
            data: ["chat.conversations": [.loaded(ChatContent.conversations)], "chat.timeline": [.loaded(ChatContent.timeline)]]
        )
        let inbox = try await run.top()
        let list = try #require(try run.resolve(["slots", "loaded", "children", "0"], in: inbox)).0
        let context = run.context(inbox)
        let row = try #require(context.forEachContent(of: list).rows.first)
        #expect(row.locals.sensitiveNames.contains("item"))
        let content = try #require(list.node.slots["content"])
        guard case .component(let tapped, _) = context.resolve(content, at: list.path.appending("slots").appending("content"), locals: row.locals) else {
            Issue.record("The inbox row isn't drawn")
            return
        }
        #expect(await run.run("tap", on: tapped, in: inbox))
        let conversation = try await run.top()
        #expect(conversation.instance.screen == "conversation")
        await run.runtime.runner.start(.appear, of: conversation)?.value
        #expect(await run.recorder.calls == [
            CapabilityRecorder.Call(name: "conversation.markRead", arguments: ["conversationID": .string("c-1")])
        ])
        #expect(!run.entries("renderer.actions").contains { $0.message.hasPrefix("Refused") })
    }
}

/// The host a link that leaves the app is shown with is the one NamusKitUI's `LinkDestination` reads, the one place
/// that decides where a link goes; its own tests cover every form a host takes.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LinkHostTests {
    static let project = MiniProject.home(
        manifest: #""capabilities": ["link.open"], "links": { "local": { "url": "https://0x7f.1/help", "opens": "browser" } }"#,
        body: #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "link.open", "link": "local" } ] } }"#
    )

    @Test func theQuestionNamesTheHostTheBrowserReaches() async throws {
        let run = try await TestRun.start(Self.project, allowing: ["link.open"])
        let session = try await run.top()
        let button = try #require(try run.resolve([], in: session)).0
        let task = try #require(run.start("tap", on: button, in: session))
        await run.until { session.pendingLink != nil }
        #expect(session.pendingLink?.destination.host == "127.0.0.1")
        session.answerPendingLink(false)
        await task.value
        #expect(run.links.outside.isEmpty)
    }
}
