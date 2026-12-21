import SwiftUI
import Testing
@testable import NamusKitUI

struct SelectionMarkToggleTests {
    @Test("VoiceOver reads a toggle by its own label, selected while it's on, and its row takes taps as a button's")
    func accessibility() {
        let off = SelectionMarkToggleLook.accessibility(isOn: false)
        #expect(off.label == .own, "the toggle's own label, which Voice Control and the keyboard know it by too")
        #expect(off.value == nil)
        #expect(off.traits == .isToggle)
        #expect(!off.isHidden)
        #expect(off.actions.isEmpty)
        #expect(
            off.activation == ViewAccessibility.ActionValue(SelectionMarkToggleLook.Action.toggle),
            "a tap's own toggle, which does nothing while the toggle is disabled"
        )
        let whileOn = SelectionMarkToggleLook.accessibility(isOn: true)
        #expect(whileOn.traits == [.isToggle, .isSelected])
        #expect((ButtonChromeLook.labelAccessibility.minimumHitSide ?? 0) >= HitArea.minimumSize)
    }

    @Test("Drawn, the checkbox gives its row's button the minimum tap area and reads as a toggle")
    @MainActor
    func appliesItsReading() {
        let applied = AppliedAccessibilityReading.values(
            in: Toggle(isOn: .constant(true)) { Text(verbatim: "Select all") }.toggleStyle(.selectionMark)
        )
        #expect(applied.contains(SelectionMarkToggleLook.accessibility(isOn: true)))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("The mark sits beside the label, and above it at the accessibility text sizes, as side-by-side parts stack",
          arguments: DynamicTypeSize.allCases)
    func stacksAtAccessibilitySizes(size: DynamicTypeSize) {
        let theme = ResolvedTheme(theme: .glass, settings: AccessibilityPreferences(dynamicTypeSize: size))
        #expect(theme.stacksContent == size.isAccessibilitySize, "\(size)")
        #expect(theme.stacksContent == (size >= .accessibility1))
    }

    @Test("The label is the primary text colour, and the kit's disabled colour while disabled")
    func labelColour() {
        let palette = Theme.glass.palette(for: .light)
        #expect(SelectionMarkToggleLook.labelColor(isEnabled: true, in: palette) == palette.primaryText)
        #expect(SelectionMarkToggleLook.labelColor(isEnabled: false, in: palette)
            == SurfaceContent.disabled.text(in: palette))
    }

    @Test("The label reads as text on every surface, enabled or not, for every brand and appearance")
    func labelContrast() {
        for testCase in ContrastCases.cases {
            for isEnabled in [true, false] {
                let colour = SelectionMarkToggleLook.labelColor(isEnabled: isEnabled, in: testCase.palette)
                for surface in testCase.surfaces {
                    let ratio = colour.contrastRatio(with: surface)
                    #expect(testCase.text.isMet(by: ratio), "\(testCase.name), enabled: \(isEnabled): \(ratio)")
                }
            }
        }
    }

    @Test("The mark is the checkbox kind: an empty box off, a checked box on, so on shows by shape too")
    func mark() {
        #expect(SelectionMarkLook.symbol(.multiple, isSelected: false) == "square")
        #expect(SelectionMarkLook.symbol(.multiple, isSelected: true) == "checkmark.square.fill")
    }

    @Test("It writes under its own category, as the kit's other toggles do through their shared events")
    func category() {
        #expect(SelectionMarkToggle.category == "ui.selection-mark-toggle")
    }
}
