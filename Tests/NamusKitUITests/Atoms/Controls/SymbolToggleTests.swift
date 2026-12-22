import SwiftUI
import Testing
@testable import NamusKitUI

struct SymbolToggleTests {
    @Test("On, the symbol is in the tone; off, the colour for marks; disabled, the kit's disabled colour around it",
          arguments: Tone.allCases)
    func colouring(tone: Tone) {
        #expect(SymbolToggleLook.coloring(isOn: true, isEnabled: true, tone: tone) == .tone(tone))
        #expect(SymbolToggleLook.coloring(isOn: false, isEnabled: true, tone: tone) == .neutral)
        for isOn in [true, false] {
            #expect(SymbolToggleLook.coloring(isOn: isOn, isEnabled: false, tone: tone) == .inherited)
        }
        let palette = Theme.glass.palette(for: .light)
        #expect(SymbolToggleLook.disabledColor(in: palette) == palette.secondaryText)
    }

    @Test("On or off, enabled or not, the symbol shows on every surface, for every brand and appearance")
    func symbolShows() {
        for testCase in ContrastCases.cases {
            for tone in Tone.allCases {
                for (isOn, isEnabled) in [(true, true), (false, true), (true, false)] {
                    let coloring = SymbolToggleLook.coloring(isOn: isOn, isEnabled: isEnabled, tone: tone)
                    let colour = coloring.color(in: testCase.palette)
                        ?? SymbolToggleLook.disabledColor(in: testCase.palette)
                    for surface in testCase.surfaces {
                        let ratio = colour.contrastRatio(with: surface)
                        #expect(testCase.nonText.isMet(by: ratio), "\(testCase.name), \(tone), on: \(isOn): \(ratio)")
                    }
                }
            }
        }
    }
}

@MainActor
struct SymbolToggleHapticTests {
    /// The haptic played on every change of the toggle's value, so a heart the app filled as saved items loaded buzzed
    /// with no touch. Its own tap, and VoiceOver's activation of it, press the button, which no drawing off screen can.
    @Test("A change the app makes to its value plays no haptic")
    func appChangePlaysNothing() {
        func heart(_ isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: "Save to Wishlist") }
                .toggleStyle(.symbol("heart", tone: .danger))
        }
        let drawn = DrawnAccessibility(heart(false))
        #expect(drawn.appliedHaptics == [.selection])
        drawn.show(heart(true))
        drawn.show(heart(false))
        #expect(drawn.playedHaptics.isEmpty, "the app saved it, then took it back: nothing a person did")
    }
}

struct SymbolToggleAccessibilityTests {
    @Test("VoiceOver reads a symbol toggle by the label it was given, as a toggle, selected while it's on")
    func reading() {
        #expect(
            SymbolToggleLook.accessibility(isOn: false) == ViewAccessibility(label: .configuration, traits: .isToggle)
        )
        #expect(
            SymbolToggleLook.accessibility(isOn: true)
                == ViewAccessibility(label: .configuration, traits: [.isToggle, .isSelected])
        )
    }
}
