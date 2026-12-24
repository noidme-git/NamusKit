import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation template's requests for older items: one at a time, never cancelled by an item that arrives,
/// and asked again, while the top is still in view, once the conversation holds more items than when the request
/// began, whichever end they came to.
extension ConversationTemplateTests {
    @Test("An item that arrives while older items load neither cancels the request nor starts another until it ends")
    func olderRequestRunsOn() async {
        let sink = InMemoryLogSink()
        let gate = LoadGate()
        let loadOlder: @MainActor () async -> Void = { await gate.load() }
        let stage = Stage(Self.conversation([1, 2], loadOlder: loadOlder, sink: sink))
        await settle()
        stage.show(Self.conversation([1, 2, 3], loadOlder: loadOlder, sink: sink))
        await settle()
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1"], "none while the first runs")
        gate.open()
        await settle()
        // The first found nothing older, but item 3 arrived at the newest end while it ran, so the conversation holds
        // more items than when it began, with the top still in view: it asks again, and that finds nothing either.
        #expect(Self.requests(in: sink) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
        #expect(gate.started == 2)
        #expect(gate.finished == 2)
        #expect(gate.cancelled == 0)
    }

    @Test("A conversation whose older items don't come asks once more as an item arrives at the newest end, no more")
    func newItemAsksOnceMore() async {
        let sink = InMemoryLogSink()
        let gate = LoadGate(isOpen: true)
        let loadOlder: @MainActor () async -> Void = { await gate.load() }
        let stage = Stage(Self.conversation([1, 2], loadOlder: loadOlder, sink: sink))
        await settle()
        #expect(Self.requests(in: sink).count == 1, "the top in view: it asks, and finds nothing")
        stage.show(Self.conversation([1, 2, 3], loadOlder: loadOlder, sink: sink))
        await settle()
        #expect(Self.requests(in: sink).count == 2, "an item at the newest end: once more, though it finds nothing")
        // Drawn again, then with that item deleted: the conversation never holds more than when that one began.
        stage.show(Self.conversation([1, 2, 3], loadOlder: loadOlder, sink: sink))
        stage.show(Self.conversation([1, 2], loadOlder: loadOlder, sink: sink))
        await settle()
        #expect(Self.requests(in: sink).count == 2, "no more")
        #expect(gate.finished == 2)
    }

    /// A short conversation of `items`, so its top stays in view, asking for older items with `loadOlder`, written to
    /// `sink`.
    private static func conversation(
        _ items: [Int],
        loadOlder: @escaping @MainActor () async -> Void,
        sink: InMemoryLogSink
    ) -> some View {
        ConversationTemplate(items: items, loadOlder: loadOlder) { item, _ in
            Text(verbatim: "\(Written.appText) \(item)")
        }
        .frame(width: 390, height: 844)
        .log(Log(category: "app", sink: sink, minimumLevel: .debug))
    }

    /// The requests for older items a conversation wrote to `sink`, first first.
    private static func requests(in sink: InMemoryLogSink) -> [String] {
        sink.entries
            .filter { entry in
                entry.category == ConversationTemplateEvents.category && entry.message.hasPrefix("loadMoreRequested")
            }
            .map(\.message)
    }
}
