import Foundation
import NamusKitCore
import Testing
@testable import NamusKitLanguage

// Each case keeps a value and the JSON content carries for it on one line, so the pair reads together.
// swiftlint:disable line_length

/// A value built in Swift, such as a provider's or a loader's, rebuilt by the rules content from the network is held
/// to: each case pairs a value with the JSON content would carry for it, at a bound or one past it, and the two fit,
/// or are refused, alike.
@Suite struct ContentRebuildTests {
    /// An app whose data file declares an enumeration and an item with an optional field, and whose manifest an image
    /// host, validated with `limits`.
    static func app(limits: Limits = .standard) throws -> ValidatedApp {
        try TestProject.minimal
            .manifest(adding: #""images": { "hosts": ["img.example.com"] }"#)
            .with("data/shop.namus.json", #"{ "namus": "0.1", "kind": "data", "id": "shop", "types": { "Shade": { "enum": ["light", "dark"] }, "Item": { "id": "id", "title": "string", "note": "string?" } } }"#)
            .validate(limits: limits)
    }

    /// A value, the JSON text content carries for it, and the type both are read as.
    struct Pair: Sendable, CustomTestStringConvertible {
        let value: Value
        let json: String
        let type: ValueType
        let reason: String
        var testDescription: String { reason }

        init(_ value: Value, _ json: String, as type: ValueType, _ reason: String) {
            self.value = value
            self.json = json
            self.type = type
            self.reason = reason
        }
    }

    /// The first moment of the year 0000, UTC, and the first of the year 10000.
    static let firstMoment = Date(timeIntervalSince1970: -62_167_392_000)
    static let endOfMoments = Date(timeIntervalSince1970: 253_402_300_800)

    /// Lists nested `levels` deep, the innermost one empty: the value, its JSON and its type.
    static func nested(_ levels: Int) -> Pair {
        var value = Value.list([])
        var type = ValueType.list(.string)
        for _ in 1..<levels {
            value = .list([value])
            type = .list(type)
        }
        let json = String(repeating: "[", count: levels) + String(repeating: "]", count: levels)
        return Pair(value, json, as: type, "lists nested \(levels) deep")
    }

    static let text = String(repeating: "a", count: Limits.standard.contentStringLength)
    static let identifier = String(repeating: "k", count: Limits.standard.contentIdentifierLength)

    static let fitting: [Pair] = [
        Pair(.bool(true), "true", as: .bool, "a bool"),
        Pair(.integer(9_007_199_254_740_992), "9007199254740992", as: .integer, "an integer of 2⁵³, a JSON number"),
        Pair(.integer(9_007_199_254_740_993), #""9007199254740993""#, as: .integer, "an integer past 2⁵³, a string of digits"),
        Pair(.integer(.max), #""9223372036854775807""#, as: .integer, "the largest 64-bit integer"),
        Pair(.integer(.min), #""-9223372036854775808""#, as: .integer, "the smallest 64-bit integer"),
        Pair(.integer(3), "3", as: .number, "a whole number as a number"),
        Pair(.number(.greatestFiniteMagnitude), "1.7976931348623157e308", as: .number, "the largest finite number"),
        Pair(.decimal(Decimal(string: "999999999999999999")!), #""999999999999999999""#, as: .decimal, "a decimal of 18 digits"),
        Pair(.decimal(Decimal(string: "-0.12345678")!), #""-0.12345678""#, as: .decimal, "a decimal of 8 places"),
        Pair(.money(amount: Decimal(string: "499.00")!, currencyCode: "EUR"), #"{"amount":"499.00","currency":"EUR"}"#, as: .money, "money"),
        Pair(.string(text), "\"\(text)\"", as: .string, "text of the content length"),
        Pair(.string("a\tb\r\nc"), #""a\tb\r\nc""#, as: .string, "text with a tab and a line break"),
        Pair(.string(identifier), "\"\(identifier)\"", as: .id, "an id of the content length"),
        Pair(.date(firstMoment), #""0000-01-01T00:00:00Z""#, as: .date, "the first moment of the year 0000"),
        Pair(.date(endOfMoments.addingTimeInterval(-1)), #""9999-12-31T23:59:59Z""#, as: .date, "the last second of the year 9999"),
        Pair(.duration(.zero), #""PT0S""#, as: .duration, "no time"),
        Pair(.duration(.seconds(9_999 * 86_400)), #""P9999D""#, as: .duration, "9,999 days"),
        Pair(.record(["url": .string("https://img.example.com/a.jpg"), "label": .string("Mug")]), #"{"url":"https://img.example.com/a.jpg","label":"Mug"}"#, as: .image, "an image"),
        Pair(.string("dark"), #""dark""#, as: .named("Shade"), "an enumeration's case"),
        Pair(.record(["id": .string("a1"), "title": .string("Mug"), "secret": .string("x")]), #"{"id":"a1","title":"Mug","secret":"x"}"#, as: .named("Item"), "a record, without the field it doesn't declare"),
        Pair(.null, "null", as: .optional(.string), "nothing, where nothing may be"),
        nested(128)
    ]

    static let refused: [Pair] = [
        Pair(.number(.infinity), "1e999", as: .number, "an infinite number"),
        Pair(.number(.nan), #""NaN""#, as: .number, "a number that isn't one"),
        Pair(.string("3"), #""3""#, as: .number, "text where a number goes"),
        Pair(.decimal(Decimal(string: "9999999999999999999")!), #""9999999999999999999""#, as: .decimal, "a decimal of 19 digits"),
        Pair(.decimal(Decimal(string: "0.123456789")!), #""0.123456789""#, as: .decimal, "a decimal of 9 places"),
        Pair(.decimal(.nan), #""NaN""#, as: .decimal, "a decimal that isn't one"),
        Pair(.money(amount: Decimal(string: "9999999999999999999")!, currencyCode: "EUR"), #"{"amount":"9999999999999999999","currency":"EUR"}"#, as: .money, "money of 19 digits"),
        Pair(.money(amount: 1, currencyCode: "EURO"), #"{"amount":"1","currency":"EURO"}"#, as: .money, "money in no ISO 4217 currency"),
        Pair(.string(text + "a"), "\"\(text)a\"", as: .string, "text past the content length"),
        Pair(.string("Hi \u{202E}there"), #""Hi \u202Ethere""#, as: .string, "text with a bidi override"),
        Pair(.string(identifier + "k"), "\"\(identifier)k\"", as: .id, "an id past the content length"),
        Pair(.string("a b"), #""a b""#, as: .id, "an id with a space"),
        Pair(.date(endOfMoments), #""9999-12-31T23:00:00-01:00""#, as: .date, "the first moment of the year 10000"),
        Pair(.date(firstMoment.addingTimeInterval(-3_600)), #""0000-01-01T00:00:00+01:00""#, as: .date, "a moment before the year 0000"),
        Pair(.date(Date(timeIntervalSince1970: 3_093_527_980_799)), #""99999-12-31T23:59:59Z""#, as: .date, "a moment of a five-digit year"),
        Pair(.record(["url": .string("https://elsewhere.example.com/a.jpg"), "label": .null]), #"{"url":"https://elsewhere.example.com/a.jpg"}"#, as: .image, "an image on a host the app doesn't declare"),
        Pair(.string("dim"), #""dim""#, as: .named("Shade"), "a case the enumeration doesn't have"),
        Pair(.record(["title": .string("Mug")]), #"{"title":"Mug"}"#, as: .named("Item"), "a record without a field it needs"),
        nested(129)
    ]

    @Test(arguments: fitting)
    func aValueFitsAsItsJSONWould(_ pair: Pair) throws {
        let decoder = ContentDecoder(app: try Self.app())
        let decoded = try decoder.decode(Data(pair.json.utf8), as: pair.type)
        let rebuilt = try decoder.rebuild(pair.value, as: pair.type)
        #expect(rebuilt.value == decoded)
        #expect(rebuilt.droppedItems == 0)
    }

    @Test(arguments: refused)
    func aValueIsRefusedAsItsJSONWouldBe(_ pair: Pair) throws {
        let decoder = ContentDecoder(app: try Self.app())
        #expect(throws: LanguageError.contentMismatch) { try decoder.decode(Data(pair.json.utf8), as: pair.type) }
        #expect(throws: LanguageError.contentMismatch) { try decoder.rebuild(pair.value, as: pair.type) }
    }

    /// A moment or a length of time no text writes, such as a fraction of a second, is held to the range text can
    /// name: a moment from the first of the year 0000 to the last of 9999, UTC, and a length from zero to 9,999 days.
    @Test(arguments: [
        (Value.duration(.milliseconds(1_500)), ValueType.duration, true),
        (.duration(.seconds(9_999 * 86_400) + .nanoseconds(1)), .duration, false),
        (.duration(.seconds(-1)), .duration, false),
        (.duration(.seconds(Int64.max)), .duration, false),
        (.date(endOfMoments.addingTimeInterval(-0.001)), .date, true),
        (.date(firstMoment.addingTimeInterval(-0.001)), .date, false),
        (.date(Date(timeIntervalSinceReferenceDate: .nan)), .date, false),
        (.date(Date(timeIntervalSinceReferenceDate: .infinity)), .date, false)
    ])
    func aMomentOrALengthNoTextWritesIsHeldToTheSameRange(_ value: Value, _ type: ValueType, _ fits: Bool) throws {
        let rebuilt = try? ContentDecoder(app: try Self.app()).rebuild(value, as: type)
        #expect(rebuilt?.value == (fits ? value : nil))
    }

    /// A list keeps the items that fit, at every depth, and counts the ones it drops, as content's lists do. A list
    /// holds a page's items at most; the value's own list holds `maximumItems` when the caller gathers pages.
    @Test func aListKeepsTheItemsThatFitAndCountsTheRest() throws {
        var limits = Limits.standard
        limits.itemsPerPage = 2
        let decoder = ContentDecoder(app: try Self.app(limits: limits))
        let lists = Value.list([.list([.string("a"), .string("hid\u{200B}den")]), .list([.string("a"), .string("b"), .string("c")])])
        let rebuilt = try decoder.rebuild(lists, as: .list(.list(.string)))
        #expect(rebuilt.value == .list([.list([.string("a")])]))
        #expect(rebuilt.droppedItems == 2)
        #expect(try decoder.decode(Data(#"[["a","hid\u200Bden"],["a","b","c"]]"#.utf8), as: .list(.list(.string))) == rebuilt.value)

        let pages = Value.list([.string("a"), .string("b"), .string("c")])
        #expect(throws: LanguageError.contentMismatch) { try decoder.rebuild(pages, as: .list(.string)) }
        #expect(throws: LanguageError.contentMismatch) { try decoder.rebuild(pages, as: .list(.string), maximumItems: 2) }
        #expect(try decoder.rebuild(pages, as: .list(.string), maximumItems: 3).value == pages)
        #expect(try decoder.rebuild(pages, as: .optional(.list(.string)), maximumItems: 3).value == pages)
        let inner = try decoder.rebuild(.list([pages]), as: .list(.list(.string)), maximumItems: 3)
        #expect(inner.value == .list([]))
        #expect(inner.droppedItems == 1)
    }

    /// A list gathered from pages holds at most the limits' `itemsPerList`, however many items its caller allows, so no
    /// caller can loosen the bound a phone relies on.
    @Test(arguments: [4, 1_000, Int.max])
    func aListGatheredFromPagesHoldsAtMostTheLimitsItemsPerList(allowing allowed: Int) throws {
        var limits = Limits.standard
        limits.itemsPerPage = 2
        limits.itemsPerList = 3
        let decoder = ContentDecoder(app: try Self.app(limits: limits))
        let full = Value.list([.string("a"), .string("b"), .string("c")])
        #expect(try decoder.rebuild(full, as: .list(.string), maximumItems: allowed).value == full)
        let past = Value.list([.string("a"), .string("b"), .string("c"), .string("d")])
        #expect(throws: LanguageError.contentMismatch) { try decoder.rebuild(past, as: .list(.string), maximumItems: allowed) }
    }

    /// Rebuilding writes nothing: a live source rebuilds each time it changes, so its caller notes what was refused
    /// and dropped as often as it chooses.
    @Test func rebuildingWritesNothingToTheLog() throws {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let decoder = ContentDecoder(app: try Self.app(), log: log)
        _ = try decoder.rebuild(.list([.string("a"), .string("hid\u{200B}den")]), as: .list(.string))
        _ = try? decoder.rebuild(.string("a b"), as: .id)
        #expect(sink.entries.isEmpty)
    }
}
// swiftlint:enable line_length
