#if os(macOS)
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The story viewer in a window, where its footer's reply field takes the keyboard as it does on screen.
extension StoryViewerTests {
    /// A footer whose reply field takes the keyboard as it appears, as a person's tap on it gives it.
    struct ReplyFooter: View {
        @FocusState private var isTyping: Bool
        @State private var words = ""

        var body: some View {
            TextField(String("Reply"), text: $words)
                .focused($isTyping)
                .onAppear {
                    isTyping = true
                }
        }
    }

    /// A person typing a reply under someone's last item lost it: the item played out, the app moved on to the next
    /// person, and the footer, each story's own, went with the half-typed reply and the keyboard.
    @Test("While a person types in the footer, the viewer tells the app it's paused")
    func pausedWhileTyping() {
        let record = Record(Self.at("asha"))
        let log = ComponentLog()
        let viewer = StoryViewer(Self.stories, position: record.binding) { _, item in
            Text(verbatim: item.id)
        } footer: { _ in
            ReplyFooter()
        } onPauseChange: {
            record.pauses.append($0)
        } onDismiss: {
            record.dismissed += 1
        }
        let drawn = WindowedView(
            viewer.environment(\.assistiveTechnologyOverride, false).log(log.log),
            size: CGSize(width: 390, height: 700)
        )
        defer { drawn.close() }
        drawn.settle { drawn.isEditingText && record.pauses.last == true }
        #expect(drawn.isEditingText, "the reply field has the keyboard")
        #expect(record.pauses == [true])
        #expect(log.written.contains(Written(.debug, "paused isOn=true")))
    }
}
#endif
