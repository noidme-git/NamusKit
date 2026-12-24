#if os(macOS)
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Putting the keyboard in the find bar's field as it opens.
extension FindBarTests {
    /// A screen that opens a find bar and, where it `focuses`, puts the keyboard in its field through its own focus.
    struct Finding: View {
        let focuses: Bool
        let log: Log
        @FocusState private var isFinding: Bool

        var body: some View {
            FindBar(
                text: .constant("station"),
                current: 0,
                total: 3,
                isFocused: focuses ? $isFinding : nil,
                onPrevious: {},
                onNext: {}
            )
            .log(log)
            .onAppear {
                isFinding = true
            }
        }
    }

    /// The bar's field kept its focus to itself: an app couldn't put the keyboard there as the bar opened.
    @Test("The app's focus reaches the bar's field: set as the bar opens, the keyboard is in the field")
    func focusReachesTheField() {
        let log = ComponentLog()
        let focused = WindowedView(Finding(focuses: true, log: log.log))
        defer { focused.close() }
        focused.settle { focused.isEditingText }
        #expect(focused.isEditingText)
        #expect(log.written.contains(Written(.debug, "focusChanged isFocused=true")), "the field wrote it")

        let unfocused = ComponentLog()
        let alone = WindowedView(Finding(focuses: false, log: unfocused.log))
        defer { alone.close() }
        alone.settle()
        #expect(alone.isEditingText == false, "without the app's focus, nothing moves the keyboard")
        #expect(unfocused.written.contains(Written(.debug, "focusChanged isFocused=true")) == false)
    }
}
#endif
