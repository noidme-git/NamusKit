import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Where sensitive values come from and where they may not go, every source against every sink, each with a control
/// that passes: the table in the format's security model, proven.
@Suite struct ValidatorSensitivityTests {
    /// A place a sensitive value may not go, given the formula that computes the value.
    struct Sink: CustomTestStringConvertible, Sendable {
        let name: String
        let action: @Sendable (String) -> String
        var testDescription: String { name }
    }

    /// Where a sensitive value comes from: the screen's body around the actions a tap runs with the value, and the
    /// same body with a value that isn't sensitive.
    struct Source: CustomTestStringConvertible, Sendable {
        let name: String
        let body: @Sendable (_ actions: (String) -> String, _ isSensitive: Bool) -> String
        var testDescription: String { name }
    }

    static let sinks = [
        Sink(name: "state that isn't sensitive") { #"{ "do": "state.set", "path": "screen.copy", "value": { "=": "\#($0)" } }"# },
        Sink(name: "a link") { #"{ "do": "link.open", "link": "help", "with": { "topic": { "=": "\#($0)" } } }"# },
        Sink(name: "a backend that doesn't allow it") { #"{ "do": "api.send", "endpoint": "notes.save", "with": { "text": { "=": "\#($0)" } } }"# },
        Sink(name: "a capability's parameter that isn't sensitive") { #"{ "do": "note.tag", "with": { "label": { "=": "\#($0)" } } }"# },
        Sink(name: "a native screen's parameter that isn't sensitive") { #"{ "do": "navigate.push", "screen": "camera", "with": { "purpose": { "=": "\#($0)" } } }"# }
    ]

    /// A button that runs `actions` on a tap.
    static func button(_ actions: String) -> String {
        #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ \#(actions) ] } }"#
    }

    static let sources = [
        Source(name: "sensitive state") { actions, isSensitive in
            button(actions(isSensitive ? "screen.draft" : "screen.copy"))
        },
        Source(name: "a sensitive field of a data file's record") { actions, isSensitive in
            #"""
            { "type": "DataPhase", "props": { "data": "notes" }, "slots": { "loaded": { "type": "List", "children": [ {
              "type": "ForEach", "props": { "items": { "=": "data.notes.value" }, "key": { "=": "item.id" } },
              "slots": { "content": \#(button(actions(isSensitive ? "item.text" : "item.title"))) } } ] } } }
            """#
        },
        Source(name: "a capability's result, as sensitive as its arguments") { actions, isSensitive in
            let query = isSensitive ? "screen.draft" : "'groceries'"
            return button(#"{ "do": "note.find", "with": { "text": { "=": "\#(query)" } }, "then": [ \#(actions("result")) ] }"#)
        },
        Source(name: "a capability's result that's always sensitive") { actions, isSensitive in
            isSensitive
                ? button(#"{ "do": "contact.pick", "then": [ \#(actions("result")) ] }"#)
                : button(#"{ "do": "note.check", "with": { "text": { "=": "screen.draft" } }, "then": [ \#(actions("result ? 'kept' : 'lost'")) ] }"#)
        },
        Source(name: "a response to a sensitive request") { actions, isSensitive in
            let text = isSensitive ? "screen.draft" : "'groceries'"
            return button(#"{ "do": "api.send", "endpoint": "notes.seal", "with": { "text": { "=": "\#(text)" } }, "then": [ \#(actions("result")) ] }"#)
        },
        Source(name: "a selection a sensitive value made") { actions, isSensitive in
            let chooser = isSensitive ? "screen.draft" : "'home'"
            return button(actions("first(filter(screen.tags, it == \(chooser))) ?? ''"))
        }
    ]

    /// The project: a backend that allows sensitive values and one that doesn't, a link, a native screen, notes
    /// with a sensitive field, and the home screen's `body`, declaring the capabilities the suite uses and `extra`.
    static func project(body: String, declaring extra: String? = nil) -> TestProject {
        let declared = ["api.send", "link.open", "share.show", "note.find", "note.check", "note.tag", "contact.pick", "conversation.markRead"]
            + (extra.map { [$0] } ?? [])
        return TestProject.minimal
            .manifest(
                adding: #"""
                    "capabilities": [\#(declared.map { "\"\($0)\"" }.joined(separator: ", "))],
                    "backends": {
                      "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" },
                      "vault": { "baseURL": "https://vault.example.com/v1/", "route": "direct", "allowsSensitive": true }
                    },
                    "links": { "help": { "url": "https://help.example.com/{topic}", "params": { "topic": "string" } } }
                    """#
            )
            .with(
                "data/notes.namus.json",
                #"""
                {
                  "namus": "0.1", "kind": "data", "id": "notes",
                  "types": {
                    "Note": { "id": "id", "title": "string", "text": { "type": "string", "sensitive": true } },
                    "Receipt": { "count": "integer" }
                  },
                  "endpoints": {
                    "save": { "backend": "api", "method": "POST", "path": ["notes"], "params": { "text": "string" }, "body": { "text": { "param": "text" } }, "response": "Receipt" },
                    "seal": { "backend": "vault", "method": "POST", "path": ["seal"], "params": { "text": "string" }, "body": { "text": { "param": "text" } }, "response": "string" },
                    "list": { "backend": "api", "method": "GET", "path": ["notes"], "response": "list<Note>" }
                  },
                  "sources": { "notes": { "endpoint": "list" } }
                }
                """#
            )
            .home(extra: state, body: body)
    }

    static let state = #"""
        "state": {
          "draft": { "type": "string", "initial": "", "sensitive": true },
          "copy": { "type": "string", "initial": "" },
          "tags": { "type": "list<string>", "initial": [] },
          "position": { "type": "integer", "initial": 0 }
        },
        "data": { "notes": { "source": "notes.notes" } },
        """#

    @Test(arguments: sources, sinks)
    func aSensitiveValueDoesntGoWhereItMayNot(source: Source, sink: Sink) throws {
        let refused = Self.project(body: source.body(sink.action, true))
        #expect(refused.errors() == [.sensitiveFlow])
        try Self.project(body: source.body(sink.action, false)).validate()
    }

    // MARK: Rows a sensitive value chose

    /// A list a sensitive value chose: the tags that match the draft.
    static func rows(_ content: String) -> String {
        #"{ "type": "VStack", "children": [ \#(forEach("filter(screen.tags, it == screen.draft)", content)) ] }"#
    }

    /// A `ForEach` over `items` that binds each element as `name`, with `content` in each row.
    static func forEach(_ items: String, as name: String = "item", _ content: String) -> String {
        #"{ "type": "ForEach", "props": { "items": { "=": "\#(items)" }, "key": { "=": "\#(name)" }, "as": "\#(name)" }, "slots": { "content": \#(content) } }"#
    }

    /// A fragment whose button tags a note with the label it's given, which isn't a sensitive parameter.
    static let labelFragment = #"""
        { "namus": "0.1", "kind": "fragment", "id": "row", "params": { "label": "string" },
          "body": { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "note.tag", "with": { "label": { "=": "params.label" } } } ] } } }
        """#

    /// A fragment that marks a conversation read each time it appears.
    static let appearingFragment = #"""
        { "namus": "0.1", "kind": "fragment", "id": "seen",
          "body": { "type": "ProgressView", "on": { "appear": [ { "do": "conversation.markRead", "with": { "conversationID": "c1" } } ] } } }
        """#

    /// A row that writes a constant each time it appears.
    static let appearingRow = #"{ "type": "ProgressView", "on": { "appear": [ { "do": "state.set", "path": "screen.copy", "value": "seen" } ] } }"#

    @Test func aPersonsTapOnARowSendsTheRowsOwnValues() throws {
        let tap = #"{ "do": "state.set", "path": "screen.copy", "value": { "=": "item" } }"#
        try Self.project(body: Self.rows(Self.button(tap))).validate()
    }

    @Test func aRowsElementIsSensitiveInAnEventThatIsntAPersonsAction() {
        let row = #"{ "type": "ProgressView", "on": { "appear": [ { "do": "state.set", "path": "screen.copy", "value": { "=": "item" } } ] } }"#
        #expect(Self.project(body: Self.rows(row)).errors() == [.sensitiveFlow])
    }

    @Test func aRowsPlaceTellsWhatChoseIt() {
        let tap = #"{ "do": "state.set", "path": "screen.position", "value": { "=": "index" } }"#
        #expect(Self.project(body: Self.rows(Self.button(tap))).errors() == [.sensitiveFlow])
    }

    @Test func aFragmentGivenARowsElementGetsItSensitive() throws {
        let fragment = #"""
            { "namus": "0.1", "kind": "fragment", "id": "row", "params": { "label": "string" },
              "body": { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "note.tag", "with": { "label": { "=": "params.label" } } } ] } } }
            """#
        let insert = { (label: String) in #"{ "type": "Fragment", "props": { "fragment": "row", "label": { "=": "\#(label)" } } }"# }
        let project = Self.project(body: Self.rows(insert("item"))).with("fragments/row.namus.json", fragment)
        let errors = project.diagnostics().filter { $0.severity == .error }
        #expect(errors.map(\.code) == [.sensitiveFlow])
        #expect(errors.first?.file == "fragments/row.namus.json")
        try Self.project(body: Self.rows(insert("'home'"))).with("fragments/row.namus.json", fragment).validate()
    }

    /// What an inner row binds is chosen when its list is computed from an element the sensitive value chose, so a
    /// fragment's parameter gets it sensitive. The control's inner list doesn't read the chosen element.
    @Test(arguments: ["tag", "index == 0 ? 'first' : 'later'"])
    func aValueFromAnElementASensitiveValueChoseIsChosenToo(label: String) throws {
        let insert = #"{ "type": "Fragment", "props": { "fragment": "row", "label": { "=": "\#(label)" } } }"#
        let nested = { (inner: String) in Self.rows(Self.forEach(inner, as: "tag", insert)) }
        let refused = Self.project(body: nested("filter(screen.tags, it == item)"))
            .with("fragments/row.namus.json", Self.labelFragment)
        #expect(refused.errors() == [.sensitiveFlow])
        try Self.project(body: nested("screen.tags")).with("fragments/row.namus.json", Self.labelFragment).validate()
    }

    /// How often an `appear` runs tells how many rows a sensitive value chose, so in such a row, and in every row
    /// inside one, only a person's own action runs actions.
    @Test(arguments: [
        rows(appearingRow),
        rows(forEach("filter(screen.tags, it == item)", as: "tag", appearingRow)),
        rows(forEach("screen.tags", as: "tag", appearingRow))
    ])
    func anEventAPersonDoesntTriggerRunsNothingInARowASensitiveValueDecides(body: String) throws {
        #expect(Self.project(body: body).errors() == [.sensitiveFlow])
    }

    @Test func rowsNoSensitiveValueDecidesRunWhatTheyAppearWith() throws {
        let body = #"{ "type": "VStack", "children": [ \#(Self.forEach("filter(screen.tags, it == 'home')", Self.appearingRow)) ] }"#
        try Self.project(body: body).validate()
        try Self.project(body: Self.rows(Self.button(#"{ "do": "state.set", "path": "screen.copy", "value": "seen" }"#))).validate()
    }

    @Test func aFragmentThatActsAsItAppearsIsntInsertedInARowASensitiveValueDecides() throws {
        let insert = #"{ "type": "Fragment", "props": { "fragment": "seen" } }"#
        let refused = Self.project(body: Self.rows(insert)).with("fragments/seen.namus.json", Self.appearingFragment)
        #expect(refused.errors() == [.sensitiveFlow])
        let shown = #"{ "type": "VStack", "children": [ \#(insert) ] }"#
        try Self.project(body: shown).with("fragments/seen.namus.json", Self.appearingFragment).validate()
    }

    // MARK: The share sheet

    @Test func theShareSheetTakesSensitiveTextAPersonChoosesToShare() throws {
        let share = #"{ "do": "share.show", "text": { "=": "screen.draft" } }"#
        try Self.project(body: Self.button(share)).validate()
    }

    // MARK: Results

    /// A capability that reads the location, with no argument to follow, gives a sensitive result unless its kit
    /// vouches for it.
    @Test(arguments: [(Capability.ResultSensitivity?.none, true), (.never, false)])
    func theLocationIsSensitiveWithoutAnArgument(sensitivity: Capability.ResultSensitivity?, isRefused: Bool) {
        let vocabulary = TestVocabulary.vocabulary { registry in
            registry.add(Capability("place.current", result: .string, resultSensitivity: sensitivity, effects: [.location]) { _ in .string("") })
        }
        let send = #"{ "do": "place.current", "then": [ { "do": "api.send", "endpoint": "notes.save", "with": { "text": { "=": "result" } } } ] }"#
        let project = Self.project(body: Self.button(send), declaring: "place.current")
        #expect(project.errors(vocabulary: vocabulary) == (isRefused ? [.sensitiveFlow] : []))
    }

    @Test func aResultTheKitVouchesForIsntSensitive() throws {
        let check = #"{ "do": "note.check", "with": { "text": { "=": "screen.draft" } }, "then": [ { "do": "state.set", "path": "screen.copy", "value": { "=": "result ? 'kept' : 'lost'" } } ] }"#
        try Self.project(body: Self.button(check)).validate()
    }
}

// swiftlint:enable line_length
