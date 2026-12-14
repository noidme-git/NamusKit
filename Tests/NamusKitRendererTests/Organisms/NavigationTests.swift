import Foundation
import NamusKitCore
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

/// Where the person is: tabs, each with its own stack, presentations over them, and the system's own moves followed.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct NavigationTests {
    static let project = MiniProject(files: [
        "app.namus.json": MiniProject.manifest(navigation: #"""
        { "tabs": [
          { "id": "home", "title": { "string": "home.title" }, "systemImage": "house", "root": "home" },
          { "id": "more", "title": { "string": "home.title" }, "systemImage": "ellipsis", "root": "more" }
        ] }
        """#),
        "themes/brand.namus.json": MiniProject.theme,
        "screens/home.namus.json": MiniProject.screen("home", body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "navigate.push", "screen": "next", "with": { "name": "Ada" } } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "navigate.present", "screen": "next", "with": { "name": "Grace" }, "style": "sheet" } ] } }
        ] }
        """#),
        "screens/next.namus.json": MiniProject.screen(
            "next",
            extra: #""params": { "name": "string" },"#,
            body: #"{ "type": "Text", "props": { "text": { "=": "params.name" } } }"#
        ),
        "screens/more.namus.json": MiniProject.screen("more", body: #"{ "type": "Spacer" }"#)
    ])

    func button(_ index: Int, of run: TestRun) async throws -> (ResolvedNode, ScreenSession) {
        let session = try await run.top()
        return (try #require(try run.resolve(["children", String(index)], in: session)).0, session)
    }

    @Test func aPushCarriesItsCheckedArgumentsAndBackReturns() async throws {
        let run = try await TestRun.start(Self.project)
        let (push, home) = try await button(0, of: run)
        await run.run("tap", on: push, in: home)
        let top = try #require(run.runtime.navigation.top)
        #expect(top.screen == "next")
        #expect(top.arguments == ["name": .string("Ada")])
        let next = try await run.top()
        #expect(try run.resolve([], in: next)?.0.properties.text("text") == "Ada")
        #expect(run.runtime.navigation.back())
        #expect(run.runtime.navigation.top?.screen == "home")
        #expect(run.entries("renderer.navigation").map(\.message) == [
            "Navigated from home to next by push",
            "Navigated from next to home by back"
        ])
    }

    @Test func aStackGoesNoDeeperThanItsLimit() async throws {
        var limits = RendererLimits()
        limits.stackDepth = 1
        let run = try await TestRun.start(Self.project, limits: limits)
        #expect(run.runtime.navigation.push(ScreenInstance(screen: "next", arguments: ["name": .string("A")])))
        #expect(!run.runtime.navigation.push(ScreenInstance(screen: "next", arguments: ["name": .string("B")])))
        #expect(run.entries("renderer.navigation").last?.level == .warning)
    }

    @Test func presentationsGoNoDeeperThanTheirLimit() async throws {
        var limits = RendererLimits()
        limits.presentationDepth = 1
        let run = try await TestRun.start(Self.project, limits: limits)
        let first = ScreenInstance(screen: "next", arguments: ["name": .string("A")])
        let second = ScreenInstance(screen: "next", arguments: ["name": .string("B")])
        #expect(run.runtime.navigation.present(first, style: .sheet))
        #expect(!run.runtime.navigation.present(second, style: .sheet))
        #expect(run.runtime.navigation.presented.count == 1)
        #expect(run.entries("renderer.navigation").last?.message.hasPrefix("Refused a present") == true)
    }

    @Test func aScreenIsPreparedWhenNavigationReachesItAndLetGoWhenItLeaves() async throws {
        let run = try await TestRun.start(Self.project)
        let (push, home) = try await button(0, of: run)
        await run.run("tap", on: push, in: home)
        let next = try #require(run.runtime.navigation.top)
        let session = try #require(run.runtime.existingSession(for: next))
        #expect(run.runtime.navigation.back())
        run.runtime.releaseSessions()
        #expect(run.runtime.existingSession(for: next) == nil)
        #expect(session.isStopped)
        #expect(run.entries("renderer").contains {
            $0.level == .debug && $0.message == "Let go of the session of screen next"
        })
    }

    @Test func aContentStringWithALineFeedIsAScreenArgument() async throws {
        let home = MiniProject.screen(
            "home",
            extra: #""state": { "name": { "type": "string", "initial": "" } },"#,
            body: #"""
            { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
              { "do": "navigate.push", "screen": "next", "with": { "name": { "=": "screen.name" } } } ] } }
            """#
        )
        let run = try await TestRun.start(Self.project.with("screens/home.namus.json", home))
        let session = try await run.top()
        #expect(session.store.set(.string("Two\nlines"), at: "name") == .success(.changed))
        let button = try #require(try run.resolve([], in: session)).0
        await run.run("tap", on: button, in: session)
        #expect(run.runtime.navigation.top?.arguments["name"] == .string("Two\nlines"))
    }

    @Test func aPresentedScreenHasItsOwnStackAndDismissReturns() async throws {
        let run = try await TestRun.start(Self.project)
        let (present, home) = try await button(1, of: run)
        await run.run("tap", on: present, in: home)
        #expect(run.runtime.navigation.presented.map(\.style) == [.sheet])
        #expect(run.runtime.navigation.top?.arguments == ["name": .string("Grace")])
        #expect(run.runtime.navigation.push(ScreenInstance(screen: "more")))
        #expect(run.runtime.navigation.presented.first?.path.map(\.screen) == ["more"])
        #expect(run.runtime.navigation.dismiss())
        #expect(run.runtime.navigation.top?.screen == "home")
        #expect(run.runtime.navigation.paths["home"]?.isEmpty == true)
    }

    @Test func eachTabKeepsItsOwnStack() async throws {
        let run = try await TestRun.start(Self.project)
        let navigation = run.runtime.navigation
        #expect(navigation.selectedTab == "home")
        navigation.push(ScreenInstance(screen: "next", arguments: ["name": .string("A")]))
        #expect(navigation.select(tab: "more"))
        #expect(navigation.top?.screen == "more")
        #expect(navigation.select(tab: "home"))
        #expect(navigation.top?.screen == "next")
        #expect(!navigation.select(tab: "missing"))
    }

    @Test func theSystemsBackIsFollowedOnlyWhenItShortensTheStack() async throws {
        let run = try await TestRun.start(Self.project)
        let navigation = run.runtime.navigation
        let first = ScreenInstance(screen: "next", arguments: ["name": .string("A")])
        let second = ScreenInstance(screen: "more")
        navigation.push(first)
        navigation.push(second)
        #expect(!navigation.follow([second], in: "home"))
        #expect(!navigation.follow([first, second, first], in: "home"))
        #expect(navigation.follow([first], in: "home"))
        #expect(navigation.top == first)
    }

    @Test func theSystemsDismissalTakesEveryPresentationOverIt() async throws {
        let run = try await TestRun.start(Self.project)
        let navigation = run.runtime.navigation
        navigation.present(ScreenInstance(screen: "more"), style: .sheet)
        navigation.present(ScreenInstance(screen: "more"), style: .fullScreen)
        #expect(navigation.followDismissal(of: 0))
        #expect(navigation.presented.isEmpty)
        #expect(!navigation.followDismissal(of: 0))
    }
}
