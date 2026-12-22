import SwiftUI
import Testing
@testable import NamusKitUI

/// How a symbol draws itself in: the theme's motion decides it in one place, `motionSymbolDraw(isDrawn:)`, beside the
/// symbol swap, so every part that draws a symbol in answers Reduce Motion alike. The Mac draws no animation off
/// screen, so the decision is read as a value, and a part's use of it where its source sets it.
@MainActor
struct SymbolDrawTests {
    @Test(
        "A symbol draws in with the system's draw-on effect, and fades in where the theme's motion is reduced",
        arguments: [
            (Theme.MotionStyle.standard, MotionSymbolDraw.Entrance.drawOn),
            (.calm, .drawOn),
            (.expressive, .drawOn),
            (.reduced, .fade)
        ]
    )
    func entrance(style: Theme.MotionStyle, expected: MotionSymbolDraw.Entrance) {
        #expect(MotionSymbolDraw.entrance(in: style) == expected)
    }

    @Test("Reduce Motion reduces the theme's motion, so a symbol under it fades in rather than draws")
    func reduceMotionFades() {
        let settings = AccessibilityPreferences(reducesMotion: true)
        #expect(MotionSymbolDraw.entrance(in: Theme.MotionStyle.expressive.resolved(for: settings)) == .fade)
    }
}
