import Foundation
import NamusKitCore
import NamusKitLanguage
import SwiftUI
import Testing
@testable import NamusKitRenderer

// Fixtures and cases stay on one line each, so a case reads as the file or the action it stands for.
// swiftlint:disable line_length

/// Every root a formula reads keeps, as the renderer draws a value and passes it on, the sensitivity the validator
/// proved: `result` as the language's one rule makes it, `index` as its list, and a field its record marks sensitive
/// at any depth, read through data, an element, state, a binding, a result or a fragment's parameter. Each case that
/// must stay plain is a control, so a renderer that drew everything private would fail too.
extension SourceSensitivityTests {
    // MARK: Fixtures

    /// Where a parcel goes: the street is personal, the city isn't.
    nonisolated static let recipient = RecordType("Recipient", fields: [RecordType.Field("city", .string), RecordType.Field("street", .string, isSensitive: true)])
    /// A parcel: its status is plain, and its recipient holds a sensitive field one level down.
    nonisolated static let parcel = RecordType("Parcel", fields: [RecordType.Field("id", .id), RecordType.Field("status", .string), RecordType.Field("recipient", .named("Recipient"))])
    nonisolated static let parcelValue: Value = .record(["id": .string("p-1"), "status": .string("On its way"), "recipient": .record(["city": .string("Pune"), "street": .string("12 Hill Road")])])
    /// A control an app draws itself, bound to the parcel a person picks.
    nonisolated static let picker = ComponentSchema("app.ParcelPicker", properties: [.binding("selection", .optional(.named("Parcel")))])

    /// The records, and a capability for each sensitivity a registration may state, or none.
    nonisolated static func register(_ registry: inout Registry) {
        registry.add(recipient)
        registry.add(parcel)
        registry.add(picker)
        let text = [ParameterDeclaration("text", .string, isSensitive: true)]
        registry.add(NamusKitLanguage.Capability("note.summary", result: .string, effects: []) { _ in .string("Milk, eggs") })
        registry.add(NamusKitLanguage.Capability("contact.pick", result: .string, resultSensitivity: .always, effects: []) { _ in .string("Asha") })
        registry.add(NamusKitLanguage.Capability("note.find", parameters: text, result: .string, resultSensitivity: .followsArguments, effects: []) { _ in .string("Milk") })
        registry.add(NamusKitLanguage.Capability("note.label", parameters: text, result: .string, resultSensitivity: .never, effects: []) { _ in .string("Groceries") })
        registry.add(NamusKitLanguage.Capability("parcel.track", result: .named("Parcel"), resultSensitivity: .never, effects: []) { _ in parcelValue })
    }

    /// Endpoints with each mark an endpoint may state, or none.
    static let notes = #"{ "namus": "0.1", "kind": "data", "id": "notes", "endpoints": { "stamp": { "backend": "vault", "method": "POST", "path": ["stamp"], "params": { "text": "string" }, "body": { "text": { "param": "text" } }, "response": "string" }, "seal": { "backend": "vault", "method": "POST", "path": ["seal"], "params": { "text": "string" }, "body": { "text": { "param": "text" } }, "response": "string", "sensitive": false }, "diary": { "backend": "vault", "method": "POST", "path": ["diary"], "response": "string", "sensitive": true } } }"#
    /// A parcel and a list of them, from endpoints that say their responses are plain.
    static let parcels = #"{ "namus": "0.1", "kind": "data", "id": "parcels", "endpoints": { "one": { "backend": "vault", "method": "GET", "path": ["parcel"], "response": "Parcel", "sensitive": false }, "all": { "backend": "vault", "method": "GET", "path": ["parcels"], "response": "list<Parcel>", "sensitive": false } }, "sources": { "parcel": { "endpoint": "one" }, "parcels": { "endpoint": "all" } } }"#
    /// A fragment that shows the street of the recipient it's given.
    static let address = #"{ "namus": "0.1", "kind": "fragment", "id": "address", "params": { "to": "Recipient" }, "body": { "type": "Text", "props": { "text": { "=": "params.to.street" } } } }"#

    /// A home screen with `body`, a sensitive draft and list, a plain list and query, a parcel in state and two parcel
    /// sources; and the next screen, which shows the value it's given.
    static func roots(_ body: String) -> MiniProject {
        MiniProject.home(
            manifest: #""capabilities": ["api.send", "note.summary", "contact.pick", "note.find", "note.label", "parcel.track"], "backends": { "vault": { "baseURL": "https://vault.example.com/v1/", "route": "direct", "allowsSensitive": true } }"#,
            extra: #""state": { "draft": { "type": "string", "initial": "milk", "sensitive": true }, "secrets": { "type": "list<string>", "initial": ["a", "b"], "sensitive": true }, "tags": { "type": "list<string>", "initial": ["a", "b"] }, "picked": { "type": "Parcel?", "initial": null }, "query": { "type": "string", "initial": "" } }, "data": { "parcel": { "source": "parcels.parcel" }, "parcels": { "source": "parcels.parcels" } },"#,
            body: body
        )
        .with("data/notes.namus.json", notes)
        .with("data/parcels.namus.json", parcels)
        .with("fragments/address.namus.json", address)
        .with("screens/next.namus.json", MiniProject.screen("next", extra: #""params": { "value": "string" },"#, body: #"{ "type": "Text", "props": { "text": { "=": "params.value" } } }"#))
        .adding(words: ["row.place": "Row %lld"])
    }

    /// A run of `roots(body)`, its capabilities allowed, its endpoints answered, its sources loaded and its picker
    /// drawn.
    static func start(_ body: String) async throws -> TestRun {
        let answers = ["notes.stamp", "notes.seal", "notes.diary"].map { (QualifiedName(stringLiteral: $0), Data(#""Kept""#.utf8)) }
        let backends = ScriptedBackends(answers: Dictionary(uniqueKeysWithValues: answers))
        return try await TestRun.start(
            roots(body),
            allowing: ["api.send", "note.summary", "contact.pick", "note.find", "note.label", "parcel.track"],
            data: ["parcels.parcel": [.loaded(parcelValue)], "parcels.parcels": [.loaded(.list([parcelValue]))]],
            configure: { configuration in
                configuration.backends = backends
                try? configuration.adapters.add(ComponentAdapter(picker) { _ in EmptyView() })
            },
            adding: { register(&$0) }
        )
    }

    /// What `node` draws as a component, or nil.
    static func component(_ resolution: NodeResolution) -> (ResolvedNode, ResolvedModifiers)? {
        guard case .component(let node, let modifiers) = resolution else { return nil }
        return (node, modifiers)
    }

    /// What each row of the `ForEach` `list` draws in its content slot, resolved with the row's names in scope.
    static func rows(of list: ResolvedNode, _ run: TestRun, _ session: ScreenSession) throws -> [(ResolvedNode, ResolvedModifiers)] {
        let context = run.context(session)
        let content = try #require(list.node.slots["content"])
        let path = list.path.appending("slots").appending("content")
        return try context.forEachContent(of: list).rows.map { row in
            try #require(component(context.resolve(content, at: path, locals: row.locals)))
        }
    }

    // MARK: Results

    /// An action that runs `effect`, then pushes the next screen with `read`, as `then` reads it.
    nonisolated static func pushing(_ read: String, after effect: String) -> String {
        #"{ \#(effect), "then": [ { "do": "navigate.push", "screen": "next", "with": { "value": { "=": "\#(read)" } } } ] }"#
    }

    /// A tap's action, and whether what it pushes on is sensitive.
    struct Pushed: Sendable, CustomTestStringConvertible {
        let name: String
        let action: String
        let isSensitive: Bool
        var testDescription: String { name }
    }

    nonisolated static let pushed = [
        Pushed(name: "a capability's result whose registration doesn't say", action: pushing("result", after: #""do": "note.summary""#), isSensitive: true),
        Pushed(name: "a capability's result that's always sensitive", action: pushing("result", after: #""do": "contact.pick""#), isSensitive: true),
        Pushed(name: "a result that follows a sensitive argument", action: pushing("result", after: #""do": "note.find", "with": { "text": { "=": "screen.draft" } }"#), isSensitive: true),
        Pushed(name: "a result that follows a plain argument", action: pushing("result", after: #""do": "note.find", "with": { "text": { "=": "'milk'" } }"#), isSensitive: false),
        Pushed(name: "a result its kit vouches for, though given a sensitive argument", action: pushing("result", after: #""do": "note.label", "with": { "text": { "=": "screen.draft" } }"#), isSensitive: false),
        Pushed(name: "a response whose endpoint doesn't say", action: pushing("result", after: #""do": "api.send", "endpoint": "notes.stamp", "with": { "text": { "=": "'milk'" } }"#), isSensitive: true),
        Pushed(name: "a plain response to a plain request", action: pushing("result", after: #""do": "api.send", "endpoint": "notes.seal", "with": { "text": { "=": "'milk'" } }"#), isSensitive: false),
        Pushed(name: "a plain response to a sensitive request", action: pushing("result", after: #""do": "api.send", "endpoint": "notes.seal", "with": { "text": { "=": "screen.draft" } }"#), isSensitive: true),
        Pushed(name: "a response its endpoint says is sensitive", action: pushing("result", after: #""do": "api.send", "endpoint": "notes.diary""#), isSensitive: true),
        Pushed(name: "a field a plain result's record marks sensitive, one level down", action: pushing("result.recipient.street", after: #""do": "parcel.track""#), isSensitive: true),
        Pushed(name: "a plain field of a plain result", action: pushing("result.status", after: #""do": "parcel.track""#), isSensitive: false),
        Pushed(name: "a result that follows an earlier sensitive result", action: #"{ "do": "contact.pick", "then": [ \#(pushing("result", after: #""do": "note.find", "with": { "text": { "=": "result" } }"#)) ] }"#, isSensitive: true),
        Pushed(name: "a plain result after a sensitive one", action: #"{ "do": "contact.pick", "then": [ \#(pushing("result", after: #""do": "note.label", "with": { "text": { "=": "result" } }"#)) ] }"#, isSensitive: false)
    ]

    /// What a `then` pushes on from `result` goes to the next screen as sensitive exactly when the validator counts
    /// it sensitive, so that screen draws it private; a plain result goes on plain.
    @Test(arguments: pushed)
    func aResultGoesOnAsSensitiveAsTheLanguageSays(_ given: Pushed) async throws {
        let run = try await Self.start(#"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ \#(given.action) ] } }"#)
        let session = try await run.top()
        let (button, _) = try #require(try run.resolve([], in: session))
        await run.run("tap", on: button, in: session)
        let next = try #require(run.runtime.navigation.top)
        #expect(next.screen == "next")
        #expect(next.sensitiveArguments == (given.isSensitive ? ["value"] : []))
        let (_, shown) = try #require(try run.resolve([], in: try await run.top()))
        #expect(shown.isPrivacySensitive == given.isSensitive)
    }

    // MARK: Indexes

    /// A row's words that read only its `index`.
    static let place = #"{ "type": "Text", "props": { "text": { "string": "row.place", "args": [ { "=": "index" } ] } } }"#

    /// A row's place tells which elements a list holds, so `index` is drawn private in a list that's sensitive and
    /// plain in one that isn't; a nested list's `index` is its own list's, whatever the list around it is.
    @Test func anIndexIsAsSensitiveAsItsList() async throws {
        let run = try await Self.start(
            #"""
            { "type": "VStack", "children": [
              { "type": "ForEach", "props": { "items": { "=": "screen.secrets" }, "key": { "=": "item" } }, "slots": { "content": \#(Self.place) } },
              { "type": "ForEach", "props": { "items": { "=": "screen.tags" }, "key": { "=": "item" } }, "slots": { "content": \#(Self.place) } },
              { "type": "ForEach", "props": { "items": { "=": "screen.secrets" }, "key": { "=": "secret" }, "as": "secret" }, "slots": { "content":
                { "type": "ForEach", "props": { "items": { "=": "screen.tags" }, "key": { "=": "item" } }, "slots": { "content": \#(Self.place) } } } }
            ] }
            """#
        )
        let session = try await run.top()
        let list = { (index: Int) in try #require(try run.resolve(["children", String(index)], in: session)).0 }
        let secret = try Self.rows(of: try list(0), run, session)
        let plain = try Self.rows(of: try list(1), run, session)
        let nested = try Self.rows(of: try list(2), run, session).flatMap { try Self.rows(of: $0.0, run, session) }
        #expect(secret.count == 2 && secret.allSatisfy(\.1.isPrivacySensitive))
        #expect(plain.count == 2 && plain.allSatisfy { !$0.1.isPrivacySensitive })
        #expect(nested.count == 4 && nested.allSatisfy { !$0.1.isPrivacySensitive })
    }

    // MARK: Fields

    /// A field its record marks sensitive is drawn private however deep it sits under a plain value: read through a
    /// source, a list's element, state, or a fragment's parameter given the record that holds it. A plain field
    /// beside it, through a source or state, stays plain.
    @Test func aFieldMarkedSensitiveIsDrawnPrivateAtAnyDepth() async throws {
        let run = try await Self.start(
            #"""
            { "type": "VStack", "children": [
              { "type": "DataPhase", "props": { "data": "parcel" }, "slots": { "loaded": { "type": "VStack", "children": [
                { "type": "Text", "props": { "text": { "=": "data.parcel.value.recipient.street" } } },
                { "type": "Text", "props": { "text": { "=": "data.parcel.value.recipient.city" } } },
                { "type": "Fragment", "props": { "fragment": "address", "to": { "=": "data.parcel.value.recipient" } } }
              ] } } },
              { "type": "DataPhase", "props": { "data": "parcels" }, "slots": { "loaded":
                { "type": "ForEach", "props": { "items": { "=": "data.parcels.value" }, "key": { "=": "item.id" } }, "slots": { "content": { "type": "Text", "props": { "text": { "=": "item.recipient.street" } } } } } } },
              { "type": "Text", "if": { "=": "screen.picked != null" }, "props": { "text": { "=": "screen.picked.recipient.street" } } },
              { "type": "Text", "if": { "=": "screen.picked != null" }, "props": { "text": { "=": "screen.picked.status" } } }
            ] }
            """#
        )
        let session = try await run.top()
        await run.until { session.sources["parcel"]?.state.phase == .loaded && session.sources["parcels"]?.state.phase == .loaded }
        session.store.set(Self.parcelValue, at: "picked")
        let drawn = { (tokens: [String]) in try #require(try run.resolve(tokens, in: session)) }
        let loaded = ["children", "0", "slots", "loaded", "children"]

        #expect(try drawn(loaded + ["0"]).1.isPrivacySensitive, "a source's field two levels down")
        #expect(try drawn(loaded + ["1"]).1.isPrivacySensitive == false, "a plain field beside it")
        let fragment = try drawn(loaded + ["2"])
        #expect(fragment.1.isPrivacySensitive, "a fragment given the record that holds it")
        guard case .fragment(let definition, let inner) = run.context(session).fragment(of: fragment.0.node, locals: LocalScope()) else {
            Issue.record("The fragment wasn't inserted")
            return
        }
        let insideFragment = try #require(Self.component(run.context(session).resolve(definition.body, at: JSONPointer.root.appending("body"), locals: inner)))
        #expect(insideFragment.1.isPrivacySensitive, "the field, read inside the fragment")
        let rows = try Self.rows(of: try drawn(["children", "1", "slots", "loaded"]).0, run, session)
        #expect(rows.count == 1 && rows.allSatisfy(\.1.isPrivacySensitive), "a list's element")
        #expect(try drawn(["children", "2"]).1.isPrivacySensitive, "state that holds the record")
        #expect(try drawn(["children", "3"]).1.isPrivacySensitive == false, "a plain field of state")
    }

    // MARK: Bindings

    /// A control bound to state is drawn as private as a formula that reads the same state: state declared sensitive,
    /// or state whose record holds a field marked sensitive at any depth. A control bound to plain state stays plain.
    @Test func aBindingIsAsSensitiveAsTheStateItBinds() async throws {
        let run = try await Self.start(
            #"""
            { "type": "VStack", "children": [
              { "type": "app.ParcelPicker", "props": { "selection": { "bind": "screen.picked" } } },
              { "type": "TextField", "props": { "text": { "bind": "screen.draft" } }, "a11y": { "label": { "verbatim": "Draft" } } },
              { "type": "TextField", "props": { "text": { "bind": "screen.query" } }, "a11y": { "label": { "verbatim": "Search" } } }
            ] }
            """#
        )
        let session = try await run.top()
        let drawn = { (index: Int) in try #require(try run.resolve(["children", String(index)], in: session)).1 }
        #expect(try drawn(0).isPrivacySensitive, "state whose record holds a sensitive field, two levels down")
        #expect(try drawn(1).isPrivacySensitive, "state declared sensitive")
        #expect(try drawn(2).isPrivacySensitive == false, "plain state")
    }
}
// swiftlint:enable line_length
