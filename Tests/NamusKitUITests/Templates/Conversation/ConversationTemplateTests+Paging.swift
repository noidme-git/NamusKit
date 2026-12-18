import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation template's requests for older items: one at a time, never cancelled by an item that arrives,
/// and asked again once a request returns with the top still in view.
extension ConversationTemplateTests {
    @Test("An item that arrives while older items load neither cancels the request nor starts another until it ends")
    func olderRequestRunsOn() async {
        let sink = InMemoryLogSink()
        let gate = LoadGate()
        let loadOlder: @MainActor () async -> Void = { await gate.load() }
        func conversation(_ items: [Int]) -> some View {
            ConversationTemplate(items: items, loadOlder: loadOlder) { item, _ in
                Text(verbatim: "\(LogCoverageTests.appText) \(item)")
            }
            .frame(width: 390, height: 844)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        func requests() -> [String] {
            sink.entries.filter { entry in
                entry.category == ConversationTemplateEvents.category && entry.message.hasPrefix("loadMoreRequested")
            }
            .map(\.message)
        }
        let stage = Stage(conversation([1, 2]))
        await settle()
        stage.show(conversation([1, 2, 3]))
        await settle()
        #expect(requests() == ["loadMoreRequested request=1"], "none while the first runs")
        gate.open()
        await settle()
        // The first came back with an item more and the top still in view: the follow-up, which brings nothing.
        #expect(requests() == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
        #expect(gate.started == 2)
        #expect(gate.finished == 2)
        #expect(gate.cancelled == 0)
    }
}
