import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures stay on one line each, so a case reads as the file it stands for.
// swiftlint:disable line_length

/// What the validator proved sensitive on a screen is what the renderer redacts, passes on as sensitive and tells the
/// loader: a source the screen asks with a sensitive value is as sensitive as one its definition marks, though its
/// endpoint says its response is plain.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SourceSensitivityTests {
    static let data = #"{ "namus": "0.1", "kind": "data", "id": "notes", "endpoints": { "search": { "backend": "vault", "method": "GET", "path": ["search"], "params": { "text": "string" }, "query": { "q": { "param": "text" } }, "response": "string", "sensitive": false } }, "sources": { "search": { "endpoint": "search" } } }"#

    /// A home screen that asks one source twice, once with its sensitive draft and once with a plain query, shows
    /// both, and opens the next screen with what the draft found.
    static let project = MiniProject.home(
        manifest: #""backends": { "vault": { "baseURL": "https://vault.example.com/v1/", "route": "direct", "allowsSensitive": true } }"#,
        extra: #""state": { "draft": { "type": "string", "initial": "milk", "sensitive": true }, "query": { "type": "string", "initial": "milk" } }, "data": { "found": { "source": "notes.search", "with": { "text": { "=": "screen.draft" } } }, "listed": { "source": "notes.search", "with": { "text": { "=": "screen.query" } } } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Text", "props": { "text": { "=": "data.found.value ?? ''" } } },
          { "type": "Text", "props": { "text": { "=": "data.listed.value ?? ''" } } },
          { "type": "DataPhase", "props": { "data": "found" }, "slots": { "loaded": { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "navigate.push", "screen": "next", "with": { "title": { "=": "data.found.value" } } } ] } } } }
        ] }
        """#
    )
    .with("data/notes.namus.json", data)
    .with("screens/next.namus.json", MiniProject.screen("next", extra: #""params": { "title": "string" },"#, body: #"{ "type": "Text", "props": { "text": { "=": "params.title" } } }"#))

    /// A node that shows what the draft found is drawn private, so it's redacted in the app switcher and in widgets;
    /// one that shows what the query found isn't.
    @Test func aSourceAskedWithASensitiveValueIsDrawnPrivate() async throws {
        let run = try await TestRun.start(Self.project, data: ["notes.search": [.loaded(.string("Milk, two litres"))]])
        let session = try await run.top()
        await run.until { session.sources["found"]?.state.phase == .loaded && session.sources["listed"]?.state.phase == .loaded }
        let (_, found) = try #require(try run.resolve(["children", "0"], in: session))
        let (_, listed) = try #require(try run.resolve(["children", "1"], in: session))
        #expect(found.isPrivacySensitive)
        #expect(listed.isPrivacySensitive == false)
    }

    /// What the draft found goes to the next screen as a sensitive argument, so that screen draws it private too.
    @Test func whatASensitiveRequestFoundGoesOnAsSensitive() async throws {
        let run = try await TestRun.start(Self.project, data: ["notes.search": [.loaded(.string("Milk, two litres"))]])
        let session = try await run.top()
        await run.until { session.sources["found"]?.state.phase == .loaded }
        let (button, _) = try #require(try run.resolve(["children", "2", "slots", "loaded"], in: session))
        await run.run("tap", on: button, in: session)
        let next = try #require(run.runtime.navigation.top)
        #expect(next.screen == "next")
        #expect(next.sensitiveArguments == ["title"])
    }

    /// The loader is told which requests give back personal data, so it never has to work it out.
    @Test func theLoaderIsToldWhichRequestsAreSensitive() async throws {
        let loader = ScriptedDataSources()
        let run = try await TestRun.start(Self.project, configure: { $0.data = loader })
        _ = try await run.top()
        await loader.waitForRequests(2)
        let requests = Dictionary(uniqueKeysWithValues: loader.requests.map { ($0.name, $0) })
        #expect(requests["found"]?.isSensitive == true)
        #expect(requests["listed"]?.isSensitive == false)
        #expect(requests["found"]?.definition.isSensitive == false)
    }
}
// swiftlint:enable line_length
