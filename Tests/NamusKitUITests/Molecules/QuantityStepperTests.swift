import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct QuantityStepperTests {
    @Test("At the lowest quantity the minus is a trash can where the app removes the line, else disabled")
    func states() {
        let lowest = QuantityStepperState(value: 1, range: 1...10, canRemove: true)
        #expect(lowest.removesOnDecrement)
        #expect(!lowest.canDecrement)
        #expect(lowest.canIncrement)
        let kept = QuantityStepperState(value: 1, range: 1...10, canRemove: false)
        #expect(!kept.removesOnDecrement)
        #expect(!kept.canDecrement)
        let middle = QuantityStepperState(value: 4, range: 1...10, canRemove: true)
        #expect(middle.canDecrement && middle.canIncrement && !middle.removesOnDecrement)
        let highest = QuantityStepperState(value: 10, range: 1...10, canRemove: true)
        #expect(!highest.canIncrement)
        #expect(QuantityStepperState(value: 40, range: 1...10, canRemove: false).value == 10)
        #expect(QuantityStepperState(value: -3, range: 1...10, canRemove: false).value == 1)
        #expect(QuantityStepperRules(range: 1...10, step: 0).step == 1, "a step is at least 1")
        #expect(QuantityStepperRules(range: 1...10, onRemove: {}).state(at: 1) == lowest)
    }

    @Test("A step adds or takes away the step, kept within the range; one past the highest is refused at warning")
    func steps() {
        let log = MoleculeLog()
        let events = QuantityStepperEvents(log: log.log)
        let value = MoleculeValue(8)
        func perform(_ action: QuantityStepperAction, step: Int = 1, onRemove: (() -> Void)? = nil) {
            QuantityStepperRules(range: 1...10, step: step, onRemove: onRemove)
                .perform(action, source: .button, value: value.binding, events: events)
        }
        perform(.increment, step: 5)
        #expect(value.value == 10)
        perform(.increment)
        #expect(value.value == 10)
        perform(.decrement, step: 20)
        #expect(value.value == 1)
        perform(.decrement)
        #expect(value.value == 1, "without onRemove, the lowest quantity stays")
        var removed = 0
        perform(.decrement) { removed += 1 }
        perform(.remove) { removed += 1 }
        #expect(removed == 2)
        #expect(value.value == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "incremented source=button"),
            LogCoverageTests.Written(.warning, "atMaximum"),
            LogCoverageTests.Written(.info, "decremented source=button"),
            LogCoverageTests.Written(.info, "removeTapped source=button"),
            LogCoverageTests.Written(.info, "removeTapped source=button")
        ])
    }

    @Test("VoiceOver reads the number as Quantity with its value, adjustable, with Remove where the app removes")
    func words() {
        let removable = AccessibilityWords(QuantityStepperLook.valueAccessibility(value: 2, canRemove: true))
        #expect(removable.label == "Quantity")
        #expect(removable.value == "2")
        #expect(removable.hint == nil)
        #expect(removable.actionNames == ["Remove"])
        #expect(removable.inputLabels == ["Quantity"])
        let kept = AccessibilityWords(QuantityStepperLook.valueAccessibility(value: 1_204, canRemove: false))
        #expect(kept.value == "1,204")
        #expect(kept.actionNames.isEmpty)
    }

    @Test("A swipe up adds one and a swipe down takes one away, as the buttons do")
    func adjustable() throws {
        let accessibility = QuantityStepperLook.valueAccessibility(value: 2, canRemove: true)
        let adjustment = try #require(accessibility.adjustment)
        #expect(adjustment.increment.value(as: QuantityStepperAction.self) == .increment)
        #expect(adjustment.decrement.value(as: QuantityStepperAction.self) == .decrement)
        #expect(accessibility.actions.first?.action.value(as: QuantityStepperAction.self) == .remove)
        #expect(accessibility.element == .ignoringParts)
        #expect(QuantityStepperLook.accessibility.element == .container)
    }

    @Test("As drawn, the stepper is a group holding the adjustable number, the minus and the plus")
    func drawn() {
        let applied = AppliedAccessibilityReading.values(in: QuantityStepper(value: .constant(2), in: 1...10) {})
        #expect(applied.contains(QuantityStepperLook.accessibility))
        #expect(applied.contains(QuantityStepperLook.valueAccessibility(value: 2, canRemove: true)))
    }

    /// Each button is the kit's icon button, so Voice Control shows its name and the keyboard's focus draws the
    /// theme's ring around it, which ``FocusRingTests`` and the icon button's own tests prove.
    @Test("Voice Control answers to each button by its name, and each button takes the keyboard's focus ring")
    func voiceControl() {
        func names(_ view: some View) -> [String?] {
            AppliedAccessibilityReading.values(in: view)
                .filter { !$0.inputLabels.isEmpty }
                .flatMap { AccessibilityWords($0).inputLabels }
        }
        let middle = names(QuantityStepper(value: .constant(2), in: 1...10) {})
        #expect(middle.contains("Decrease quantity"))
        #expect(middle.contains("Increase quantity"))
        #expect(middle.contains("Quantity"))
        let lowest = names(QuantityStepper(value: .constant(1), in: 1...10) {})
        #expect(lowest.contains("Remove"))
        #expect(!lowest.contains("Decrease quantity"))
        let applied = AppliedAccessibilityReading.values(in: QuantityStepper(value: .constant(2), in: 1...10))
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 2, "both buttons' chrome")
    }

    @Test(
        "The trash can, leading, is on the left left to right and on the right right to left, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let palette = family.theme.palette(for: .light)
        let trash = ButtonColors.colors(.borderless, tone: .danger, isEnabled: true, in: palette).label
        try MoleculeDirection.expect(
            trash,
            isLeading: true,
            in: QuantityStepper(value: .constant(1), in: 1...10) {},
            family: family,
            direction: direction
        )
    }

    @Test(
        "The number draws in the script's own digits, inside the stepper, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try MoleculeScripts.expectNativeDigits(
            QuantityStepper(value: .constant(7), in: 1...10) {},
            sample: sample,
            textSize: textSize
        )
    }

    @Test("Its buttons, number and spacing come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = QuantityStepperMetrics(QuantityStepperTokens(), in: theme)
        #expect(standard.controlSize == .small)
        #expect(standard.valueRole == .label)
        #expect(standard.spacing == theme.spacing.xSmall)
        let custom = QuantityStepperMetrics(
            QuantityStepperTokens(controlSize: .large, valueRole: .emphasis, spacing: 12),
            in: theme
        )
        #expect(custom.controlSize == .large)
        #expect(custom.valueRole == .emphasis)
        #expect(custom.spacing == TokenSafety.length((12 * theme.density.scale).rounded()))
    }
}
