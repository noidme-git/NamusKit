import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What the kit's toggle styles write: one set of events, under each style's own category.
@MainActor
struct ToggleEventsTests {
    @Test(
        "A tap writes the value it turns to, at info, under the toggle's category, then turns it over",
        arguments: [ChipToggle.category, SymbolToggle.category], [false, true]
    )
    func toggle(category: String, wasOn: Bool) {
        let sink = InMemoryLogSink()
        let value = ToggleValue(isOn: wasOn)
        let isOn = Binding(get: { value.isOn }, set: { value.isOn = $0 })
        let events = ToggleEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug), category: category)
        events.toggle(isOn)
        #expect(value.isOn == !wasOn)
        #expect(sink.entries.map { "\($0.category) \($0.level) \($0.message)" } == [
            "\(category) info toggled isOn=\(!wasOn)"
        ])
    }

    @Test("Each change of a toggle's value is written at debug, under its category", arguments: [false, true])
    func changed(isOn: Bool) {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let events = ToggleEvents(log: log, category: ChipToggle.category)
        events.changed(isOn: isOn)
        let written = sink.entries.map { "\($0.category) \($0.level) \($0.message)" }
        #expect(written == ["ui.chip debug changed isOn=\(isOn)"])
    }
}

/// Where a test keeps a toggle's value.
@MainActor
private final class ToggleValue {
    var isOn: Bool

    init(isOn: Bool) {
        self.isOn = isOn
    }
}
