import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

/// The renderer's values: what a source reports, what the app allows, and how an adapter reads its properties.
struct AtomTests {
    @Test func aLoadedSourceWithNothingInItIsEmpty() {
        #expect(DataSourceState.loaded(.list([])).phase == .empty)
        #expect(DataSourceState.loaded(.null).phase == .empty)
        #expect(DataSourceState.loaded(.list([.integer(1)]), hasMore: true).phase == .loaded)
        #expect(DataSourceState.loaded(.list([.integer(1)]), hasMore: true).hasMore)
        #expect(DataSourceState.failed(.offline).error == .offline)
    }

    @Test func aFailedSourceKeepingAValueReadsAsThatValueDoes() {
        #expect(DataSourceState.failed(.offline).phase == .failed)
        #expect(DataSourceState.failed(.offline, keeping: .list([])).phase == .empty)
        #expect(DataSourceState.failed(.offline, keeping: .null).phase == .empty)
        #expect(DataSourceState.failed(.offline, keeping: .list([.integer(1)])).phase == .loaded)
        #expect(DataSourceState.failed(.offline, keeping: .list([])).error == .offline)
    }

    @Test func aDataPhaseFallsBackFromSlotToSlot() {
        #expect(DataPhaseView.slotNames(for: .loading) == ["loading"])
        #expect(DataPhaseView.slotNames(for: .loaded) == ["loaded"])
        #expect(DataPhaseView.slotNames(for: .empty) == ["empty", "loaded"])
        #expect(DataPhaseView.slotNames(for: .failed) == ["failed"])
    }

    @Test func thePolicyAllowsOnlyWhatItNames() {
        let policy = CapabilityPolicy(allowing: ["message.send"])
        #expect(policy.allows("message.send"))
        #expect(!policy.allows("purchase.buy"))
        #expect(!CapabilityPolicy.allowingNothing.allows("message.send"))
    }

    @Test func propertiesReadAsTheirKindsAndNothingElse() {
        let properties = ResolvedProperties(entries: [
            "title": .text("Hello"),
            "count": .value(.integer(3)),
            "price": .value(.decimal(Decimal(string: "4.50") ?? 0)),
            "isOn": .binding(StatePath(scope: .screen, key: "isOn"), .bool(true))
        ]) { _, _ in }
        #expect(properties.names == ["count", "isOn", "price", "title"])
        #expect(properties.text("title") == "Hello")
        #expect(properties.text("count") == nil)
        #expect(properties.integer("count") == 3)
        #expect(properties.number("count") == 3)
        #expect(properties.decimal("price") == Decimal(string: "4.50"))
        #expect(properties.bool("isOn") == true)
        #expect(properties["missing"] == nil)
    }

    @MainActor
    @Test func aBindingWritesThroughTheRenderer() {
        let written = Written()
        let path = StatePath(scope: .screen, key: "isOn")
        let properties = ResolvedProperties(entries: ["isOn": .binding(path, .bool(false))]) { path, value in
            written.writes.append("\(path)=\(value)")
        }
        properties.binding("isOn")?.wrappedValue = .bool(true)
        #expect(written.writes == ["\(path)=\(Value.bool(true))"])
        #expect(properties.binding("missing") == nil)
    }

    @Test func eachFallbackReasonHasAKind() {
        #expect(FallbackReason.noAdapter.kind == "noAdapter")
        #expect(FallbackReason.propertyUnavailable("title").kind == "propertyUnavailable")
        #expect(FallbackReason.nativeScreenUnavailable.kind == "nativeScreenUnavailable")
    }
}

/// The writes a binding made.
@MainActor
final class Written {
    var writes: [String] = []
}
