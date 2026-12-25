import NamusKitUI
import NamusKitUITesting
import SwiftUI
import Testing

/// A view held off screen as a screen holds it, the parts the system draws for SwiftUI among them. On iOS, SwiftUI's
/// `ImageRenderer` stopped the test process as it let go of such a part ("no current update to enqueue action to"),
/// whichever test had drawn it.
@MainActor
struct StageTests {
    @Test("A stage holds a part the system draws, such as a navigation stack, runs what appears, and lets it go")
    func holdsSystemParts() {
        let appeared = HeldValue(false)
        _ = Stage(Self.withNavigationStack(onAppear: { appeared.value = true }))
        #expect(appeared.value)
    }

    @Test("What a view holding a part the system draws applies is read, and the view let go")
    func readsBesideSystemParts() {
        let applied = AppliedAccessibilityReading.values(
            in: Self.withNavigationStack(onAppear: {}).viewAccessibility(.hidden)
        )
        #expect(applied == [.hidden])
    }

    /// A red square over a navigation stack around a blue one, each running `onAppear` as it appears: what appears
    /// inside the stack is what `ImageRenderer` let go of outside an update.
    private static func withNavigationStack(onAppear: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Color.red.frame(width: 10, height: 10).onAppear(perform: onAppear)
            NavigationStack { Color.blue.frame(width: 10, height: 10).onAppear(perform: onAppear) }
                .frame(width: 20, height: 20)
        }
    }
}
