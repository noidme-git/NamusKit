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

    /// No time passes in a test, and on iOS a window draws an animation where it stands: a call's controls, faded away
    /// as they idled, were still drawn whole.
    @Test("A stage draws a change to its view where its animation ends, as no time passes in a test")
    func drawsWhereAnimationsEnd() throws {
        func square(isShown: Bool) -> some View {
            Color(ComponentDirection.red)
                .frame(width: 10, height: 10)
                .opacity(isShown ? 1 : 0)
                .animation(.linear(duration: 60), value: isShown)
        }
        let stage = Stage(square(isShown: true))
        stage.show(square(isShown: false))
        let pixels = try #require(stage.draw().flatMap { Pixels($0) })
        #expect(pixels.count(of: ComponentDirection.red, inColumns: 0..<pixels.width) == 0, "faded away")
    }

    #if os(iOS)
    @Test("On iOS a stage that goes lets go of its view while UIKit still holds the hosting view it was drawn in")
    func letsGoWhileTheHostIsHeld() {
        weak var first: Kept?
        weak var second: Kept?
        let host = HeldValue<UIView?>(nil)
        func view(_ object: Kept) -> some View {
            Keeping(object: object).background(HandsOverItsHost(host: host))
        }
        func draw() {
            let objects = (Kept(), Kept())
            (first, second) = objects
            let stage = Stage(view(objects.0))
            stage.show(view(objects.1))
            #expect(stage.draw() != nil)
        }
        draw()
        #expect(host.value != nil, "the hosting view is held")
        #expect(first == nil, "the view first hosted")
        #expect(second == nil, "the view shown in its place")
    }
    #endif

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
