import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures and cases stay on one line each, so a case reads as the value it stands for.
// swiftlint:disable line_length

/// The door a loader's values pass before a screen sees them holds each to the rules content from the network is held
/// to, every type at its bound and one past it: what shows is what its JSON would show as, nested as deep and as long.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SourceDoorTests {
    static let data = #"{ "namus": "0.1", "kind": "data", "id": "kinds", "types": { "Shade": { "enum": ["light", "dark"] }, "Everything": { "flag": "bool", "count": "integer", "ratio": "number", "price": "decimal", "name": "string", "key": "id", "at": "date", "length": "duration", "cost": "money", "photo": "image", "shade": "Shade", "tags": "list<string>" }, "Tree": { "children": "list<Tree>?" } }, "sources": { "everything": { "static": "everything.json", "staticType": "list<Everything>" }, "tree": { "static": "tree.json", "staticType": "Tree" } } }"#

    /// A home screen that reads both sources: `everything` is asked first, then `tree`.
    static let project = MiniProject.home(
        manifest: #""images": { "hosts": ["img.example.com"] }"#,
        extra: #""data": { "everything": { "source": "kinds.everything" }, "tree": { "source": "kinds.tree" } },"#,
        body: #"{ "type": "Spacer" }"#
    )
    .with("data/kinds.namus.json", data)
    .with("data/everything.json", "[]")
    .with("data/tree.json", #"{ "children": null }"#)

    /// One field of an item set to `value`, and the field the door keeps: nil when the item doesn't fit and drops.
    struct Field: Sendable, CustomTestStringConvertible {
        let name: String
        let value: Value
        let kept: Value?
        let reason: String
        var testDescription: String { reason }

        /// A value that fits as it is.
        static func fits(_ name: String, _ value: Value, _ reason: String) -> Field {
            Field(name: name, value: value, kept: value, reason: reason)
        }

        /// A value that drops its item.
        static func drops(_ name: String, _ value: Value, _ reason: String) -> Field {
            Field(name: name, value: value, kept: nil, reason: reason)
        }
    }

    /// An item with a field of every type, each valid, and `changes` over them.
    nonisolated static func item(_ changes: [String: Value] = [:]) -> Value {
        var fields: [String: Value] = [
            "flag": .bool(true), "count": .integer(3), "ratio": .number(0.5), "price": .decimal(Decimal(string: "499.5")!),
            "name": .string("Blue mug"), "key": .string("p-1042"), "at": .date(TestRun.startDate), "length": .duration(.seconds(300)),
            "cost": .money(amount: Decimal(string: "499.5")!, currencyCode: "EUR"),
            "photo": .record(["url": .string("https://img.example.com/a.jpg"), "label": .null]), "shade": .string("dark"),
            "tags": .list([.string("new")])
        ]
        fields.merge(changes) { _, change in change }
        return .record(fields)
    }

    /// The first moment of the year 0000, UTC, as RFC 3339 names it, and the first of the year 10000.
    nonisolated static let firstMoment = Date(timeIntervalSince1970: -62_167_392_000)
    nonisolated static let endOfMoments = Date(timeIntervalSince1970: 253_402_300_800)

    nonisolated static let fields: [Field] = [
        .fits("count", .integer(.max), "the largest 64-bit integer"),
        .fits("count", .integer(.min), "the smallest 64-bit integer"),
        .fits("ratio", .number(.greatestFiniteMagnitude), "the largest finite number"),
        .fits("price", .decimal(Decimal(string: "999999999999999999")!), "a decimal of 18 digits"),
        .fits("price", .decimal(Decimal(string: "0.12345678")!), "a decimal of 8 places"),
        .fits("cost", .money(amount: Decimal(string: "9999999999.99999999")!, currencyCode: "EUR"), "money of 18 digits, 8 of them places"),
        .fits("name", .string(String(repeating: "a", count: Limits.standard.contentStringLength)), "text of the content length"),
        .fits("key", .string(String(repeating: "k", count: Limits.standard.contentIdentifierLength)), "an id of the content length"),
        .fits("at", .date(firstMoment), "the first moment of the year 0000"),
        .fits("at", .date(endOfMoments.addingTimeInterval(-0.001)), "the last millisecond of the year 9999"),
        .fits("length", .duration(.zero), "no time"),
        .fits("length", .duration(.seconds(9_999 * 86_400)), "9,999 days"),
        .fits("length", .duration(.milliseconds(1_500)), "a second and a half"),
        .fits("tags", .list(Array(repeating: .string("new"), count: Limits.standard.itemsPerPage)), "a nested list of a page's items"),
        Field(name: "tags", value: .list([.string("new"), .string("hid\u{200B}den")]), kept: .list([.string("new")]), reason: "a nested list keeps the items that fit"),
        .drops("ratio", .number(.nan), "a number that isn't one"),
        .drops("ratio", .number(.infinity), "an infinite number"),
        .drops("price", .decimal(Decimal(string: "9999999999999999999")!), "a decimal of 19 digits"),
        .drops("price", .decimal(Decimal(string: "0.123456789")!), "a decimal of 9 places"),
        .drops("price", .decimal(.nan), "a decimal that isn't one"),
        .drops("cost", .money(amount: Decimal(string: "9999999999999999999")!, currencyCode: "EUR"), "money of 19 digits"),
        .drops("cost", .money(amount: 1, currencyCode: "EURO"), "money in no ISO 4217 currency"),
        .drops("name", .string(String(repeating: "a", count: Limits.standard.contentStringLength + 1)), "text past the content length"),
        .drops("name", .string("Hi \u{202E}there"), "text with a bidi override"),
        .drops("key", .string(String(repeating: "k", count: Limits.standard.contentIdentifierLength + 1)), "an id past the content length"),
        .drops("at", .date(firstMoment.addingTimeInterval(-0.001)), "a moment before the year 0000"),
        .drops("at", .date(endOfMoments), "the first moment of the year 10000"),
        .drops("at", .date(Date(timeIntervalSinceReferenceDate: .nan)), "a moment that isn't one"),
        .drops("at", .date(Date(timeIntervalSinceReferenceDate: .infinity)), "a moment at infinity"),
        .drops("length", .duration(.seconds(9_999 * 86_400) + .nanoseconds(1)), "a length of time past 9,999 days"),
        .drops("length", .duration(.seconds(-1)), "a length of time below zero"),
        .drops("length", .duration(.seconds(Int64.max)), "a length of time no text writes"),
        .drops("tags", .list(Array(repeating: .string("new"), count: Limits.standard.itemsPerPage + 1)), "a nested list past a page's items"),
        .drops("photo", .record(["url": .string("https://elsewhere.example.com/a.jpg"), "label": .null]), "an image on a host the app doesn't declare"),
        .drops("shade", .string("dim"), "a case the enumeration doesn't have"),
        .drops("flag", .string("true"), "text where a bool goes")
    ]

    /// Each field of an item, at its bound, shows as the loader gave it; one past it, the item drops, counted once at
    /// warning, and the items beside it show. A nested list keeps the items that fit, as content's lists do.
    @Test(arguments: fields)
    func aLoadersValueIsHeldToTheRulesContentIs(_ field: Field) async throws {
        let loader = ScriptedDataSources()
        let run = try await TestRun.start(Self.project) { $0.data = loader }
        let session = try await run.top()
        loader.send(.loaded(.list([Self.item(), Self.item([field.name: field.value]), Self.item()])), on: 0)
        await run.until { session.sources["everything"]?.state.phase == .loaded }

        let shown = field.kept.map { [Self.item(), Self.item([field.name: $0]), Self.item()] } ?? [Self.item(), Self.item()]
        #expect(session.sources["everything"]?.state.value == .list(shown))
        let warnings = run.entries("renderer.data").filter { $0.level == .warning }.map(\.message)
        let dropped = field.kept != field.value ? ["Source everything dropped 1 item(s) that don't fit list<Everything>"] : []
        #expect(warnings == dropped)
    }

    /// A tree nested as deeply as content may be, 128 records and lists, shows; one level deeper fails the source,
    /// which keeps what it showed, as JSON nested that deep is refused before it's read.
    @Test func aValueNestedDeeperThanContentMayBeFailsTheSource() async throws {
        let loader = ScriptedDataSources()
        let run = try await TestRun.start(Self.project) { $0.data = loader }
        let session = try await run.top()
        let deepest = Self.tree(levels: 128)
        loader.send(.loaded(deepest), on: 1)
        await run.until { session.sources["tree"]?.state.phase == .loaded }
        #expect(session.sources["tree"]?.state.value == deepest)

        loader.send(.loaded(Self.tree(levels: 129)), on: 1)
        await run.until { session.sources["tree"]?.state.error == .failed || session.sources["tree"]?.state.value != deepest }
        #expect(session.sources["tree"]?.state.error == .failed)
        #expect(session.sources["tree"]?.state.value == deepest)
    }

    /// A tree whose records and lists nest `levels` deep, as the objects and arrays of its JSON would.
    nonisolated static func tree(levels: Int) -> Value {
        let isEven = levels.isMultiple(of: 2)
        var tree: Value = .record(["children": isEven ? .list([]) : .null])
        var nested = isEven ? 2 : 1
        while nested < levels {
            tree = .record(["children": .list([tree])])
            nested += 2
        }
        return tree
    }
}
// swiftlint:enable line_length
