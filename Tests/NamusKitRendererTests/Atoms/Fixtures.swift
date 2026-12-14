import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRendererTesting
import NamusKitUI
import Synchronization
import Testing
@testable import NamusKitRenderer

// Fixtures stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// A home screen whose buttons send a message, save a note, open a link in the browser and one in the app, show an
/// alert, send without a `catch`, and run named lists: the capabilities and confirmations most suites drive.
@MainActor
enum ActionsFixture {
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
    static func start(allowing allowed: Set<QualifiedName> = everything, limits: RendererLimits = .standard) async throws
        -> (TestRun, ScreenSession, [ResolvedNode]) {
        let run = try await TestRun.start(project, allowing: allowed, limits: limits)
        let session = try await run.top()
        var buttons: [ResolvedNode] = []
        for index in 0..<7 {
            buttons.append(try #require(try run.resolve(["children", String(index)], in: session)).0)
        }
        return (run, session, buttons)
    }
}

/// A home screen whose buttons call a capability that needs the camera, ask for a permission, and share words and a
/// link; and the shop example's product screen, whose add button sends to its backend.
@MainActor
enum SystemFixture {
    /// `error.kind` by name, as a string the outcome state holds.
    static let kind = ["refused", "cancelled", "permissionDenied", "offline"].map { "error.kind == '\($0)' ? '\($0)' : " }.joined() + "'failed'"

    static let project = MiniProject.home(
        manifest: #"""
        "capabilities": ["camera.scan", "permission.request", "share.show"],
        "links": { "help": { "url": "https://help.example.com/articles/{articleID}", "params": { "articleID": "id" }, "opens": "browser" } }
        """#,
        extra: #""state": { "outcome": { "type": "string", "initial": "" } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "camera.scan", "then": [ { "do": "state.set", "path": "screen.outcome", "value": "scanned" } ],
              "catch": [ { "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(kind)" } } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "permission.request", "permission": "camera", "then": [ { "do": "state.set", "path": "screen.outcome", "value": "granted" } ],
              "catch": [ { "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(kind)" } } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "share.show", "text": { "string": "home.title" }, "then": [ { "do": "state.set", "path": "screen.outcome", "value": "shared" } ],
              "catch": [ { "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(kind)" } } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "share.show", "link": "help", "with": { "articleID": "a-1" } } ] } }
        ] }
        """#
    )

    /// The same screen's camera and permission buttons with no `catch`, so how they end shows as the renderer's notice.
    static let uncaughtProject = MiniProject.home(
        manifest: #""capabilities": ["camera.scan", "permission.request"]"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "camera.scan" } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "permission.request", "permission": "camera" } ] } }
        ] }
        """#
    )

    /// A run of `project`, ``project`` unless another is given, with `configure` changing its configuration, its
    /// screen and its buttons.
    static func screen(_ project: MiniProject = project, configure: (inout RendererConfiguration) -> Void) async throws -> (TestRun, ScreenSession, [ResolvedNode]) {
        let run = try await TestRun.start(project, allowing: ["camera.scan", "permission.request", "share.show"], configure: configure) { registry in
            registry.add(NamusKitLanguage.Capability("camera.scan", effects: [.camera], permission: .camera) { _ in .null })
        }
        let session = try await run.top()
        let count = try #require(session.definition).body.children.count
        var buttons: [ResolvedNode] = []
        for index in 0..<count { buttons.append(try #require(try run.resolve(["children", String(index)], in: session)).0) }
        return (run, session, buttons)
    }

    /// `contacts.find`, which a kit lets any event run, needs the contacts permission. On a screen pushed over home,
    /// the first button runs it, and the second goes back first, so it runs as its screen leaves; each writes how it
    /// ended to `app.outcome`.
    static let contactsProject = MiniProject(files: [
        "app.namus.json": MiniProject.manifest(#""capabilities": ["contacts.find"], "state": { "outcome": { "type": "string", "initial": "" } }"#),
        "themes/brand.namus.json": MiniProject.theme,
        "screens/home.namus.json": MiniProject.screen("home", body: #"{ "type": "Spacer" }"#),
        "screens/next.namus.json": MiniProject.screen("next", body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ \#(findContacts) ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "navigate.back" }, \#(findContacts) ] } }
        ] }
        """#)
    ])
    static let findContacts = #"{ "do": "contacts.find", "then": [ { "do": "state.set", "path": "app.outcome", "value": "found" } ], "catch": [ { "do": "state.set", "path": "app.outcome", "value": { "=": "\#(kind)" } } ] }"#

    /// A run of ``contactsProject`` asking `permissions`, on its pushed screen, and that screen's two buttons.
    static func contactsScreen(permissions: ScriptedPermissions) async throws -> (TestRun, ScreenSession, [ResolvedNode]) {
        let run = try await TestRun.start(
            contactsProject,
            allowing: ["contacts.find"],
            configure: { $0.permissions = permissions },
            adding: { registry in
                registry.add(NamusKitLanguage.Capability("contacts.find", effects: [.contacts], trigger: .anyEvent, permission: .contacts) { _ in .null })
            }
        )
        run.runtime.navigation.push(ScreenInstance(screen: "next"))
        let session = try await run.top()
        var buttons: [ResolvedNode] = []
        for index in 0..<2 { buttons.append(try #require(try run.resolve(["children", String(index)], in: session)).0) }
        return (run, session, buttons)
    }

    /// A run of the shop example on its product screen, with `backends` answering, and its add button; its
    /// `addToCart` endpoint declares `maxResponseBytes` when it's given.
    static func productScreen(
        backends: ScriptedBackends?,
        limits: RendererLimits = .standard,
        maxResponseBytes: Int? = nil
    ) async throws -> (TestRun, ScreenSession, ResolvedNode) {
        var contents = try ExampleProjects.contents("shop")
        if let maxResponseBytes {
            let path = "data/shop.namus.json"
            let file = try #require(contents[path])
            var data = try #require(try JSONSerialization.jsonObject(with: file) as? [String: Any])
            var endpoints = try #require(data["endpoints"] as? [String: Any])
            var addToCart = try #require(endpoints["addToCart"] as? [String: Any])
            addToCart["maxResponseBytes"] = maxResponseBytes
            endpoints["addToCart"] = addToCart
            data["endpoints"] = endpoints
            contents[path] = try JSONSerialization.data(withJSONObject: data, options: [.sortedKeys, .withoutEscapingSlashes])
        }
        let run = try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            allowing: ["api.send"],
            data: ["shop.product": [.loaded(ShopContent.product())], "shop.products": [.loaded(ShopContent.rows)]],
            limits: limits
        ) { $0.backends = backends }
        let product = ScreenInstance(screen: "product", arguments: ["productID": .string("p-1")])
        #expect(run.runtime.navigation.push(product))
        let session = try await run.top()
        let bar = try #require(session.definition?.bottomBar)
        guard case .component(let button, _) = run.context(session).resolve(bar, at: JSONPointer(tokens: ["bottomBar"]), locals: LocalScope()) else {
            throw BuiltInFailure.notDrawn
        }
        return (run, session, button)
    }
}

/// A home screen whose button runs one capability, registered with a timeout of its own and recording into a
/// recorder the test holds, and writes how it ended to `outcome`: `ended`, or `caught` when it failed.
@MainActor
enum TimeoutFixture {
    /// A run allowing `name`, registered with `effects` and `timeout` and recording into `gate`, its screen and its
    /// button.
    static func screen(
        _ name: QualifiedName,
        effects: Set<NamusKitLanguage.Capability.Effect>,
        timeout: NamusKitLanguage.Capability.Timeout,
        limits: RendererLimits = .standard,
        gate: CapabilityRecorder
    ) async throws -> (TestRun, ScreenSession, ResolvedNode) {
        let project = MiniProject.home(
            manifest: #""capabilities": ["\#(name.rawValue)"]"#,
            extra: #""state": { "outcome": { "type": "string", "initial": "" } },"#,
            body: #"""
            { "type": "VStack", "children": [
              { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
                { "do": "\#(name.rawValue)", "then": [ { "do": "state.set", "path": "screen.outcome", "value": "ended" } ],
                  "catch": [ { "do": "state.set", "path": "screen.outcome", "value": "caught" } ] } ] } }
            ] }
            """#
        )
        let run = try await TestRun.start(project, allowing: [name], limits: limits, adding: { registry in
            registry.add(NamusKitLanguage.Capability(name, effects: effects, timeout: timeout) { invocation in
                try await gate.call(name.rawValue, invocation.arguments)
            })
        })
        let session = try await run.top()
        return (run, session, try #require(try run.resolve(["children", "0"], in: session)).0)
    }
}

// MARK: Kept state

/// App state held to its declaration: a count kept between runs, in a range; a sensitive code of at most four
/// characters; and a screen's flag.
@MainActor
enum StateFixture {
    static let project = MiniProject.home(
        manifest: #"""
        "state": {
          "count": { "type": "integer", "initial": 1, "range": [0, 5], "persist": true },
          "code": { "type": "string", "initial": "", "maxLength": 4, "sensitive": true }
        }
        """#,
        extra: #""state": { "flag": { "type": "bool", "initial": false } },"#,
        body: #"{ "type": "Text", "props": { "text": { "string": "home.title" } } }"#
    )
}

/// A project keeping two pieces of app state, for a hosted app's runs and its data wipe step.
@MainActor
enum KeptStateFixture {
    static let project = MiniProject.home(
        manifest: #"""
        "state": {
          "count": { "type": "integer", "initial": 1, "persist": true },
          "plan": { "type": "string", "initial": "free", "persist": true }
        }
        """#,
        body: #"{ "type": "Text", "props": { "text": { "string": "home.title" } } }"#
    )
}
