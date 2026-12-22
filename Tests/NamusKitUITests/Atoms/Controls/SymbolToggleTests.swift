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
@Suite(.timeLimit(.minutes(1)))
struct SymbolToggleHapticTests {
    /// The haptic played on every change of the toggle's value, so a heart the app filled as saved items loaded buzzed
    /// with no touch.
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

    /// The symbol bounced on every change of the toggle's value, so a heart the app filled as saved items loaded moved
    /// with no touch, though its haptic stayed still. The bounce and the haptic now share one trigger, the person's
    /// turns; no drawing off screen shows a bounce, so the test reads the trigger off the haptic.
    @Test("A person's turn, by a tap or an activation, advances the trigger; a change the app makes doesn't")
    func turnsFollowThePerson() async throws {
        let saved = HeldValue(false)
        func heart() -> some View {
            Toggle(isOn: saved.binding) { Text(verbatim: "Save to Wishlist") }
                .toggleStyle(.symbol("heart", tone: .danger))
        }
        let drawn = DrawnAccessibility(heart())
        saved.value = true
        drawn.show(heart())
        #expect(drawn.playedHaptics.isEmpty, "the app saved it: nothing a person did")
        try drawn.activate()
        await settle()
        drawn.draw()
        #expect(saved.value == false, "the person's turn takes it back")
        #expect(drawn.playedHaptics == [.selection], "and advances the trigger once")
        try drawn.activate()
        await settle()
        drawn.draw()
        #expect(saved.value)
        #expect(drawn.playedHaptics == [.selection, .selection], "each turn advances it")
    }

    @Test("A disabled toggle never turns over, however it's activated, so nothing bounces or plays")
    func disabledTurnsNothing() async throws {
        let saved = HeldValue(false)
        let drawn = DrawnAccessibility(
            Toggle(isOn: saved.binding) { Text(verbatim: "Save to Wishlist") }
                .toggleStyle(.symbol("heart", tone: .danger))
                .disabled(true)
        )
        try drawn.activate()
        await settle()
        drawn.draw()
        #expect(saved.value == false)
        #expect(drawn.playedHaptics.isEmpty)
    }
}

struct SymbolToggleAccessibilityTests {
    @Test("VoiceOver reads a symbol toggle by its given label, as a toggle, selected while on; activating it turns it")
    func reading() {
        let turn = ViewAccessibility.ActionValue(SymbolToggleLook.Action.toggle)
        #expect(
            SymbolToggleLook.accessibility(isOn: false)
                == ViewAccessibility(label: .configuration, traits: .isToggle, activation: turn)
        )
        #expect(
            SymbolToggleLook.accessibility(isOn: true)
                == ViewAccessibility(label: .configuration, traits: [.isToggle, .isSelected], activation: turn)
        )
    }
}
