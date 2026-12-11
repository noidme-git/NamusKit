import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// Kept state as it's stored: every kind of value round-trips through its stored form, a value that can't be stored
/// is skipped while the rest are kept, and bytes that don't parse read as unreadable rather than as nothing.
struct PersistedStateTests {
    static let size = RecordType("Size", fields: [RecordType.Field("width", .integer), RecordType.Field("unit", .string)])

    var types: TypeCatalog {
        var types = TypeCatalog()
        types.records = ["Size": Self.size]
        return types
    }

    @Test(arguments: [
        (Value.integer(9_007_199_254_740_993), ValueType.integer),
        (.integer(-4), .integer),
        (.decimal(Decimal(string: "12.50") ?? 0), .decimal),
        (.duration(.seconds(90)), .duration),
        (.money(amount: Decimal(string: "499.00") ?? 0, currencyCode: "INR"), .money),
        (.record(["width": .integer(3), "unit": .string("cm")]), .named("Size")),
        (.list([.string("a"), .string("b")]), .list(.string)),
        (.null, .optional(.money))
    ])
    func everyKindOfValueRoundTrips(_ value: Value, _ type: ValueType) throws {
        let stored = try #require(PersistedState.json(of: value))
        #expect(PersistedState.value(from: stored, as: type, in: types) == value)
    }

    @Test func aValueWithNoStoredFormIsSkippedAndTheRestAreKept() throws {
        let store = InMemoryKeyValueStore()
        let kept = PersistedState(key: "state", store: store)
        let result = kept.save(["count": .integer(2), "ratio": .number(.nan), "price": .money(amount: 1, currencyCode: "INR")])
        #expect(result.skippedKeys == ["ratio"])
        #expect(result.isSaved)
        let loaded = try #require(kept.load())
        #expect(Set(loaded.keys) == ["count", "price"])
    }

    @Test func bytesThatDontParseAreUnreadableNotEmpty() {
        let store = InMemoryKeyValueStore()
        let kept = PersistedState(key: "state", store: store)
        #expect(kept.load() == [:])
        store.save(Data("{ not json".utf8), to: "state")
        #expect(kept.load() == nil)
    }
}
