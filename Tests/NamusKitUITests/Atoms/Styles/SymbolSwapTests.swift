import SwiftUI
import Testing
@testable import NamusKitUI

/// How a symbol changes into another: the theme's motion decides it in one place, `motionSymbolSwap()`, so every part
/// that swaps a symbol answers Reduce Motion alike.
@MainActor
struct SymbolSwapTests {
    @Test(
        "A symbol is replaced with the system's effect, and fades where motion is reduced, by the theme or the setting",
        arguments: [
            (Theme.MotionStyle.standard, false, ContentTransition.symbolEffect(.replace)),
            (.calm, false, .symbolEffect(.replace)),
            (.expressive, false, .symbolEffect(.replace)),
            (.reduced, false, .opacity),
            (.standard, true, .opacity),
            (.expressive, true, .opacity)
        ]
    )
    func swap(style: Theme.MotionStyle, reducesMotion: Bool, expected: ContentTransition) {
        let probe = TransitionProbe()
        _ = ImageRenderer(
            content: TransitionProbeView(probe: probe)
                .motionSymbolSwap()
                .theme(Theme(motion: style))
                .environment(\._accessibilityReduceMotion, reducesMotion)
        ).cgImage
        #expect(probe.transition == expected)
    }
}

/// What a probe view was given.
@MainActor
private final class TransitionProbe {
    var transition: ContentTransition?
}

/// Records the content transition it's drawn with.
private struct TransitionProbeView: View {
    let probe: TransitionProbe

    @Environment(\.contentTransition) private var transition

    var body: some View {
        Text(verbatim: record())
    }

    /// Records what the view was given, and returns its text.
    private func record() -> String {
        probe.transition = transition
        return "Probe"
    }
}
