import Foundation
import NamusKitCore
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// What a screen and the runtime start ends with them: action lists that outlive their screen or the app's host end
/// quietly, a gone screen never navigates or asks, and a host that hides and shows again listens to its data again.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LifetimeTests {
    static let project = MiniProject(files: [
        "app.namus.json": MiniProject.manifest(#"""
        "capabilities": ["note.save", "link.open"],
        "links": { "help": { "url": "https://help.example.com/articles/{articleID}", "params": { "articleID": "id" }, "opens": "browser" } },
        "state": { "flag": { "type": "bool", "initial": false }, "left": { "type": "bool", "initial": false } }
        """#),
        "themes/brand.namus.json": MiniProject.theme,
        "screens/home.namus.json": MiniProject.screen("home", body: #"{ "type": "Spacer" }"#),
        "screens/next.namus.json": MiniProject.screen("next", extra: #"""
        "on": { "disappear": [ { "do": "state.set", "path": "app.left", "value": true }, { "do": "navigate.push", "screen": "home" } ] },
        """#, body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "note.save", "with": { "text": "note" },
              "then": [ { "do": "state.set", "path": "app.flag", "value": true }, { "do": "navigate.push", "screen": "home" } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "link.open", "link": "help", "with": { "articleID": "a-1" },
              "catch": [ { "do": "state.set", "path": "app.flag", "value": true } ] } ] } }
        ] }
        """#)
    ])

    /// A run on the screen `next`, pushed over home, with its session and its two buttons.
    func startOnNext(_ run: TestRun) async throws -> (ScreenSession, [ResolvedNode]) {
        let next = ScreenInstance(screen: "next")
        #expect(run.runtime.navigation.push(next))
        let session = try await run.top()
        let buttons = try (0..<2).map { try #require(try run.resolve(["children", String($0)], in: session)).0 }
        return (session, buttons)
    }

    /// Goes back from `next`, letting its session go, as a back button does.
    func goBack(_ run: TestRun) {
        #expect(run.runtime.navigation.back())
        run.runtime.releaseSessions()
    }

    @Test func aListThatOutlivesItsScreenEndsWithoutWritingOrNavigating() async throws {
        let run = try await TestRun.start(Self.project, allowing: ["note.save", "link.open"])
        let (session, buttons) = try await startOnNext(run)
        await run.recorder.hold("note.save")
        let task = try #require(run.start("tap", on: buttons[0], in: session))
        await run.recorder.waitUntilHeld(1)
        goBack(run)
        #expect(session.isStopped)
        await run.recorder.release()
        await task.value
        #expect(run.runtime.appState.value(of: "flag") == .bool(false))
        #expect(run.runtime.navigation.paths[NavigationModel.stackID]?.isEmpty == true)
        #expect(run.entries("renderer.actions").contains { $0.level == .debug && $0.message.hasPrefix("Ended an action list") })
    }

    @Test func aGoneScreenStartsNothing() async throws {
        let run = try await TestRun.start(Self.project, allowing: ["note.save", "link.open"])
        let (session, buttons) = try await startOnNext(run)
        goBack(run)
        #expect(run.start("tap", on: buttons[0], in: session) == nil)
        #expect(await run.recorder.calls.isEmpty)
        #expect(run.entries("renderer.actions").contains { $0.message.hasPrefix("Dropped tap") && $0.message.hasSuffix("its screen has gone") })
    }

    @Test func aLinkWaitingOnAScreenThatGoesIsAnsweredNoAndNeverHangs() async throws {
        let run = try await TestRun.start(Self.project, allowing: ["note.save", "link.open"])
        let (session, buttons) = try await startOnNext(run)
        let task = try #require(run.start("tap", on: buttons[1], in: session))
        await run.until { session.pendingLink != nil }
        goBack(run)
        await task.value
        #expect(session.pendingLink == nil)
        #expect(run.links.outside.isEmpty)
        #expect(run.runtime.appState.value(of: "flag") == .bool(false))
    }

    @Test func theDisappearListOfAGoneScreenWritesStateButNeverNavigates() async throws {
        let run = try await TestRun.start(Self.project)
        let (session, _) = try await startOnNext(run)
        goBack(run)
        let task = try #require(run.runtime.runner.start(.disappear, of: session))
        await task.value
        #expect(run.runtime.appState.value(of: "left") == .bool(true))
        #expect(run.runtime.navigation.paths[NavigationModel.stackID]?.isEmpty == true)
        #expect(run.entries("renderer.actions").contains { $0.message == "Skipped navigating from a screen that has gone" })
    }

    @Test func aHostLetGoWhileACapabilityRunsEndsTheListQuietly() async throws {
        let recorder: CapabilityRecorder
        weak var released: AppRuntime?
        let task: Task<Void, Never>
        do {
            let run = try await TestRun.start(Self.project, allowing: ["note.save", "link.open"])
            let next = ScreenInstance(screen: "next")
            run.runtime.navigation.push(next)
            let session = try #require(run.runtime.prepare(next))
            let list = try #require(session.definition?.body.children.first?.events["tap"])
            recorder = run.recorder
            await recorder.hold("note.save")
            task = try #require(run.runtime.runner.perform(list, event: "tap", at: "/body/children/0", locals: LocalScope(), in: session, isUserAction: true))
            await recorder.waitUntilHeld(1)
            run.runtime.stop()
            released = run.runtime
        }
        #expect(released == nil)
        await recorder.release()
        await task.value
        #expect(await recorder.calls.map(\.name) == ["note.save"])
    }

    // MARK: Data while the host hides and shows

    static func shop() async throws -> TestRun {
        let contents = try ExampleProjects.contents("shop")
        return try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            data: ["shop.products": [.loaded(ShopContent.rows)]]
        )
    }

    @Test func stoppingKeepsStateAndStartingListensAgain() async throws {
        let run = try await Self.shop()
        let session = try await run.top()
        let cell = try #require(session.sources["products"])
        #expect(cell.state.phase == .loaded)
        run.runtime.stop()
        #expect(!session.isListening)
        #expect(!session.isStopped)
        cell.report(.loading)
        run.runtime.start()
        #expect(session.isListening)
        await run.until { cell.state.phase == .loaded }
        #expect(run.entries("renderer").contains { $0.level == .debug && $0.message.hasPrefix("Stopped") })
        #expect(run.entries("renderer").contains { $0.level == .debug && $0.message.hasPrefix("Started") })
    }

    @Test func tryAgainReportsThroughTheOpenStream() async throws {
        let run = try await Self.shop()
        let session = try await run.top()
        let cell = try #require(session.sources["products"])
        cell.report(.failed())
        let task = try #require(run.runtime.runner.retry("products", in: session))
        await task.value
        await run.until { cell.state.phase == .loaded }
        #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message == "Ran retry on products" })
    }

    @Test func aReloadOfASourceTheScreenDoesntListenToFails() async throws {
        let run = try await Self.shop()
        let session = try await run.top()
        let task = try #require(run.runtime.runner.retry("missing", in: session))
        await task.value
        #expect(run.entries("renderer.data").contains { $0.level == .warning && $0.message == "Source missing can't reload: it isn't listening" })
    }
}
