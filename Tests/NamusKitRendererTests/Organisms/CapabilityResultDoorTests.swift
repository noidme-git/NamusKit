import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures and cases stay on one line each, so a case reads as the value it stands for.
// swiftlint:disable line_length

/// The door a capability's result passes before `then` reads it holds the result to the rules content from the network
/// is held to, as the door of a loader's values does: a kit's Swift built it, often from what people sent, so it's no
/// more trusted than content. A result past a bound fails the action; one at it reaches `then` as content would.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CapabilityResultDoorTests {
    /// A reply with a field of each kind the cases change.
    nonisolated static let reply = RecordType("Reply", fields: [
        RecordType.Field("title", .string), RecordType.Field("at", .date), RecordType.Field("length", .duration),
        RecordType.Field("price", .decimal), RecordType.Field("tags", .list(.string))
    ])
    /// A tree of branches, nested as deep as a case makes it, as SourceDoorTests' trees are.
    nonisolated static let branch = RecordType("Branch", fields: [RecordType.Field("children", .optional(.list(.named("Branch"))))])

    /// A screen with a button for each capability: each puts its result in state and notes how the call ended.
    static let project = MiniProject.home(
        manifest: #""capabilities": ["reply.note", "reply.tree"]"#,
        extra: #""state": { "reply": { "type": "Reply?", "initial": null }, "branch": { "type": "Branch?", "initial": null }, "outcome": { "type": "string", "initial": "" } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "reply.note",
            "then": [ { "do": "state.set", "path": "screen.reply", "value": { "=": "result" } }, { "do": "state.set", "path": "screen.outcome", "value": "kept" } ],
            "catch": [ { "do": "state.set", "path": "screen.outcome", "value": "caught" } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "reply.tree",
            "then": [ { "do": "state.set", "path": "screen.branch", "value": { "=": "result" } }, { "do": "state.set", "path": "screen.outcome", "value": "kept" } ],
            "catch": [ { "do": "state.set", "path": "screen.outcome", "value": "caught" } ] } ] } }
        ] }
        """#
    )

    /// One result a capability returns, and what `then` gets: nil when the call fails.
    struct Case: Sendable, CustomTestStringConvertible {
        /// Whether the result is a reply, rather than a tree.
        let isReply: Bool
        let value: Value
        let kept: Value?
        let reason: String
        var testDescription: String { reason }

        /// A reply with `changes` over a valid one, kept with `kept` over it, or refused when `kept` is nil.
        static func reply(_ changes: [String: Value], keeping kept: [String: Value]?, _ reason: String) -> Case {
            Case(isReply: true, value: CapabilityResultDoorTests.reply(changes), kept: kept.map(CapabilityResultDoorTests.reply), reason: reason)
        }

        /// A tree `levels` deep, kept as it is or refused.
        static func tree(levels: Int, isKept: Bool, _ reason: String) -> Case {
            let tree = SourceDoorTests.tree(levels: levels)
            return Case(isReply: false, value: tree, kept: isKept ? tree : nil, reason: reason)
        }

        /// The capability that returns the result, the state `then` puts it in, and the type it's declared as.
        var capability: String { isReply ? "reply.note" : "reply.tree" }
        var state: Identifier { isReply ? "reply" : "branch" }
        var typeName: String { isReply ? "Reply" : "Branch" }
    }

    /// A valid reply, with `changes` over its fields.
    nonisolated static func reply(_ changes: [String: Value] = [:]) -> Value {
        var fields: [String: Value] = [
            "title": .string("Blue mug"), "at": .date(TestRun.startDate), "length": .duration(.seconds(300)),
            "price": .decimal(Decimal(string: "499.5")!), "tags": .list([.string("new")])
        ]
        fields.merge(changes) { _, change in change }
        return .record(fields)
    }

    nonisolated static let longest = String(repeating: "a", count: Limits.standard.contentStringLength)
    nonisolated static let days = Duration.seconds(9_999 * 86_400)
    nonisolated static let digits = Decimal(string: "999999999999999999")!

    nonisolated static let cases: [Case] = [
        .reply([:], keeping: [:], "a reply that fits as it is"),
        .reply(["title": .string(longest)], keeping: ["title": .string(longest)], "text of the content length"),
        .reply(["at": .date(SourceDoorTests.firstMoment)], keeping: ["at": .date(SourceDoorTests.firstMoment)], "the first moment of the year 0000"),
        .reply(["length": .duration(days)], keeping: ["length": .duration(days)], "9,999 days"),
        .reply(["price": .decimal(digits)], keeping: ["price": .decimal(digits)], "a decimal of 18 digits"),
        .reply(["tags": .list([.string("new"), .string("hid\u{200B}den")])], keeping: ["tags": .list([.string("new")])], "a list keeps the items that fit"),
        .tree(levels: 128, isKept: true, "a tree as deep as content may be"),
        .reply(["title": .string("Hi \u{202E}there")], keeping: nil, "text with a bidi override"),
        .reply(["title": .string(longest + "a")], keeping: nil, "text past the content length"),
        .reply(["at": .date(Date(timeIntervalSinceReferenceDate: .nan))], keeping: nil, "a moment that isn't one"),
        .reply(["at": .date(SourceDoorTests.endOfMoments)], keeping: nil, "the first moment of the year 10000"),
        .reply(["length": .duration(days + .nanoseconds(1))], keeping: nil, "a length of time past 9,999 days"),
        .reply(["length": .duration(.seconds(-1))], keeping: nil, "a length of time below zero"),
        .reply(["price": .decimal(digits * 10 + 9)], keeping: nil, "a decimal of 19 digits"),
        .reply(["tags": .list(Array(repeating: .string("new"), count: Limits.standard.itemsPerPage + 1))], keeping: nil, "a list past a page's items"),
        .tree(levels: 129, isKept: false, "a tree deeper than content may be")
    ]

    /// Each result reaches `then` as its content would, or, past a bound, fails the action, logged at error, and its
    /// `catch` runs. A list keeps the items that fit, and the items it drops are noted at warning.
    @Test(arguments: cases)
    func aResultIsHeldToTheRulesContentIs(_ given: Case) async throws {
        let value = given.value
        let run = try await TestRun.start(Self.project, allowing: ["reply.note", "reply.tree"], adding: { registry in
            registry.add(CapabilityResultDoorTests.reply)
            registry.add(CapabilityResultDoorTests.branch)
            registry.add(NamusKitLanguage.Capability("reply.note", result: .named("Reply"), resultSensitivity: .never, effects: []) { _ in value })
            registry.add(NamusKitLanguage.Capability("reply.tree", result: .named("Branch"), resultSensitivity: .never, effects: []) { _ in value })
        })
        let session = try await run.top()
        let (button, _) = try #require(try run.resolve(["children", given.isReply ? "0" : "1"], in: session))
        await run.run("tap", on: button, in: session)

        let errors = run.entries("renderer.actions").filter { $0.level == .error }.map(\.message)
        let warnings = run.entries("renderer.actions").filter { $0.level == .warning }.map(\.message)
        if let kept = given.kept {
            #expect(session.store.value(of: "outcome") == .string("kept"))
            #expect(session.store.value(of: given.state) == kept)
            #expect(errors.isEmpty)
            let dropped = kept != value ? ["\(given.capability) dropped 1 item(s) of its result that don't fit \(given.typeName)"] : []
            #expect(warnings == dropped)
        } else {
            #expect(session.store.value(of: "outcome") == .string("caught"))
            #expect(session.store.value(of: given.state) == .null)
            #expect(errors == ["\(given.capability) failed: its result doesn't fit its declared type"])
        }
    }
}
// swiftlint:enable line_length
