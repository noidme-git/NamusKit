import Foundation
import NamusKitLanguage
import NamusKitUI
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// The renderer's own capabilities run, each through the seam the app's configuration gives it: from a person's action
/// and never from an event no person started, with the arguments the definition gives, handing `then` its result and
/// `catch` its error's kind, and refused as unavailable when the app gave no seam.
///
/// A library app's home screen holds one button for each; each writes how its action ended to `outcome`.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BuiltInEffectTests {
    /// One of the renderer's own capabilities; its raw value is the index of the button that runs it.
    enum Effect: Int, CaseIterable, CustomTestStringConvertible {
        case send, share, requestPermission, openLink

        /// The capability, as the manifest declares it.
        var name: QualifiedName {
            switch self {
            case .send: "api.send"
            case .share: "share.show"
            case .requestPermission: "permission.request"
            case .openLink: "link.open"
            }
        }

        /// What its `then` writes to `outcome`.
        var succeeded: String {
            switch self {
            case .send: "sent"
            case .share: "shared"
            case .requestPermission: "granted"
            case .openLink: "opened"
            }
        }

        /// The `error.kind` its `catch` reads when its seam doesn't do what was asked: a backend that fails, a share
        /// sheet the person closes, a permission they decline, a link no route takes.
        var failed: String {
            switch self {
            case .send, .openLink: "failed"
            case .share: "cancelled"
            case .requestPermission: "permissionDenied"
            }
        }

        var testDescription: String { name.rawValue }
    }

    /// The fakes an app's configuration gives for the effects: a backend, a share sheet and a permission requester,
    /// each doing what it's asked, or each failing; the in-app link opener is the run's own, which takes a link or not.
    @MainActor
    struct Seams {
        let backends: ScriptedBackends
        let sharing: ScriptedSharing
        let permissions: ScriptedPermissions
        let opensLinks: Bool

        init(failing: Bool = false) {
            backends = ScriptedBackends(answers: failing ? [:] : ["library.placeHold": Data(#"{"position":4}"#.utf8)])
            sharing = ScriptedSharing(shares: !failing)
            permissions = ScriptedPermissions(answers: [.microphone: failing ? .denied : .authorized])
            opensLinks = !failing
        }

        /// Whether no seam was reached: no request sent, nothing offered to share, no permission asked for.
        var reachedNothing: Bool {
            backends.requests.isEmpty && sharing.shared.isEmpty && permissions.asked.isEmpty
        }
    }

    static let caught = #"{ "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(SystemFixture.kind)" } }"#

    static func outcome(_ word: String) -> String {
        #"{ "do": "state.set", "path": "screen.outcome", "value": "\#(word)" }"#
    }

    /// Four buttons: one places a hold on a book through the library's backend, one shares the book's link, one asks
    /// for the microphone, one opens the book's page in the app.
    static let project = MiniProject.home(
        manifest: #"""
        "capabilities": ["api.send", "share.show", "permission.request", "link.open"],
        "backends": { "library": { "baseURL": "https://api.library.example/v1/", "route": "direct" } },
        "links": { "book": { "url": "https://library.example/books/{bookID}", "params": { "bookID": "id" }, "opens": "inApp" } }
        """#,
        extra: #"""
        "state": {
          "bookID": { "type": "id", "initial": "b-7" },
          "copies": { "type": "integer", "initial": 2 },
          "position": { "type": "integer", "initial": 0, "sensitive": true },
          "isGranted": { "type": "bool", "initial": false },
          "outcome": { "type": "string", "initial": "" }
        },
        """#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "api.send", "endpoint": "library.placeHold", "with": { "bookID": { "=": "screen.bookID" }, "copies": { "=": "screen.copies" } },
              "then": [ { "do": "state.set", "path": "screen.position", "value": { "=": "result.position" } }, \#(outcome("sent")) ],
              "catch": [ \#(caught) ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "share.show", "link": "book", "with": { "bookID": { "=": "screen.bookID" } },
              "then": [ \#(outcome("shared")) ], "catch": [ \#(caught) ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "permission.request", "permission": "microphone",
              "then": [ { "do": "state.set", "path": "screen.isGranted", "value": { "=": "result" } }, \#(outcome("granted")) ],
              "catch": [ \#(caught) ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "link.open", "link": "book", "with": { "bookID": { "=": "screen.bookID" } },
              "then": [ \#(outcome("opened")) ], "catch": [ \#(caught) ] } ] } }
        ] }
        """#
    ).with("data/library.namus.json", #"""
    { "namus": "0.1", "kind": "data", "id": "library",
      "types": { "Hold": { "position": "integer" } },
      "endpoints": {
        "placeHold": { "backend": "library", "method": "POST", "path": ["books", { "param": "bookID" }, "holds"],
          "params": { "bookID": "id", "copies": "integer" }, "body": { "copies": { "param": "copies" } }, "response": "Hold" }
      } }
    """#)

    /// A run of ``project`` allowing every effect, with `seams` in its configuration, or with none at all, not even an
    /// in-app link opener; its screen and its buttons.
    func start(_ seams: Seams?) async throws -> (TestRun, ScreenSession, [ResolvedNode]) {
        let run = try await TestRun.start(Self.project, allowing: Set(Effect.allCases.map(\.name))) { configuration in
            configuration.backends = seams?.backends
            configuration.sharing = seams?.sharing
            configuration.permissions = seams?.permissions
            if seams == nil { configuration.inAppLinks = nil }
        }
        run.links.opensInside = seams?.opensLinks ?? false
        let session = try await run.top()
        let buttons = try Effect.allCases.map { try #require(try run.resolve(["children", String($0.rawValue)], in: session)).0 }
        return (run, session, buttons)
    }

    /// The class is every capability the renderer provides itself.
    @Test func theCasesAreEveryCapabilityTheRendererProvides() {
        #expect(Set(Effect.allCases.map(\.name)) == ActionRunner.builtInCapabilities)
    }

    /// From a person's tap each reaches its seam with the definition's arguments, and its `then` runs, reading what it
    /// gave: the response's fields, or, for a permission, that it was granted.
    @Test(arguments: Effect.allCases)
    func runsFromAPersonsActionThroughItsSeam(_ effect: Effect) async throws {
        let seams = Seams()
        let (run, session, buttons) = try await start(seams)
        #expect(await run.run("tap", on: buttons[effect.rawValue], in: session))
        let page = try #require(URL(string: "https://library.example/books/b-7"))
        switch effect {
        case .send:
            let request = try #require(seams.backends.requests.first)
            #expect(seams.backends.requests.count == 1)
            #expect(request.endpoint == "library.placeHold" && request.backend == "library" && request.method == .post)
            #expect(request.path.description == "books/b-7/holds" && request.query.isEmpty)
            #expect(request.body.map { String(decoding: $0, as: UTF8.self) } == #"{"copies":2}"#)
            #expect(session.store.value(of: "position") == .integer(4))
        case .share:
            #expect(seams.sharing.shared == [.link(page)])
        case .requestPermission:
            #expect(seams.permissions.asked == [.microphone])
            #expect(session.store.value(of: "isGranted") == .bool(true))
        case .openLink:
            #expect(run.links.inside == [page])
        }
        #expect(session.store.value(of: "outcome") == .string(effect.succeeded))
        #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message.hasPrefix("\(effect.name) succeeded") })
    }

    /// When its seam doesn't do what was asked, each runs its `catch`, which reads why.
    @Test(arguments: Effect.allCases)
    func handsItsErrorsKindToItsCatch(_ effect: Effect) async throws {
        let (run, session, buttons) = try await start(Seams(failing: true))
        #expect(await run.run("tap", on: buttons[effect.rawValue], in: session))
        #expect(session.store.value(of: "outcome") == .string(effect.failed))
    }

    /// With no seam each is refused as unavailable, and its `catch` reads `refused`.
    @Test(arguments: Effect.allCases)
    func isRefusedAsUnavailableWithNoSeam(_ effect: Effect) async throws {
        let (run, session, buttons) = try await start(nil)
        #expect(await run.run("tap", on: buttons[effect.rawValue], in: session))
        #expect(session.store.value(of: "outcome") == .string("refused"))
        #expect(run.entries("renderer.actions").contains { $0.level == .warning && $0.message == "Refused \(effect.name): unavailable" })
    }

    /// From an event no person started each is refused before it reaches its seam.
    @Test(arguments: Effect.allCases)
    func neverRunsFromAnEventNoPersonStarted(_ effect: Effect) async throws {
        let seams = Seams()
        let (run, session, buttons) = try await start(seams)
        #expect(await run.run("tap", on: buttons[effect.rawValue], in: session, isUserAction: false))
        #expect(seams.reachedNothing && run.links.inside.isEmpty)
        #expect(session.store.value(of: "outcome") == .string("refused"))
        #expect(run.entries("renderer.actions").contains { $0.level == .warning && $0.message == "Refused \(effect.name): notUserAction" })
    }
}
