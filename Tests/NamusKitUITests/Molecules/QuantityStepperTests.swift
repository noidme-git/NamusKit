import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct QuantityStepperTests {
    static let english = Locale(identifier: "en_IN")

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

    @Test("The first button is the minus, disabled at the lowest quantity, or there the trash can that removes")
    func decreaseButton() {
        let minus = QuantityStepperDecrease(QuantityStepperState(value: 2, range: 1...10, canRemove: true))
        #expect(minus.systemImage == "minus" && minus.action == .decrement && minus.role == nil && minus.isEnabled)
        #expect(minus.style == .borderless)
        let trash = QuantityStepperDecrease(QuantityStepperState(value: 1, range: 1...10, canRemove: true))
        #expect(trash.systemImage == "trash" && trash.action == .remove && trash.role == .destructive)
        #expect(trash.style == .borderless(.danger) && trash.isEnabled)
        #expect(trash.title.key == KitWords.removeLine.key)
        let stopped = QuantityStepperDecrease(QuantityStepperState(value: 1, range: 1...10, canRemove: false))
        #expect(stopped.action == .decrement && !stopped.isEnabled)
    }

    /// An if/else built a different minus and trash can, so at 1 the button under VoiceOver's or the keyboard's focus
    /// was replaced: focus jumped away, and a quick second tap meant for the minus landed on the trash can.
    @Test("The minus and the trash can are one button, so it keeps its identity and focus as the quantity reaches 1")
    func decreaseKeepsIdentity() {
        let stepper = QuantityStepper(value: .constant(2), in: 1...10) {}
        let structure = String(reflecting: type(of: stepper.body))
        #expect(structure.components(separatedBy: "IconButton").count - 1 == 2, "the minus or trash, and the plus")
    }

    @Test("A quantity the app sets outside the range is shown and read as the nearest end, as the buttons treat it")
    func outOfRangeShownWithinRange() {
        let applied = AppliedAccessibilityReading.values(in: QuantityStepper(value: .constant(0), in: 1...10) {})
        #expect(applied.contains(QuantityStepperLook.valueAccessibility(value: 1, canRemove: true)))
        #expect(!applied.contains(QuantityStepperLook.valueAccessibility(value: 0, canRemove: true)))
    }

    @Test("A step adds or takes away the step, kept within the range; one past either end is refused at warning")
    func steps() {
        let log = ComponentLog()
        let events = QuantityStepperEvents(log: log.log)
        let value = HeldValue(8)
        func perform(_ action: QuantityStepperAction, step: Int = 1, onRemove: (() -> Void)? = nil) -> Bool {
            QuantityStepperRules(range: 1...10, step: step, onRemove: onRemove)
                .perform(action, source: .button, value: value.binding, events: events)
        }
        #expect(perform(.increment, step: 5), "a step taken")
        #expect(value.value == 10)
        #expect(!perform(.increment), "one refused")
        #expect(value.value == 10)
        #expect(perform(.decrement, step: 20))
        #expect(value.value == 1)
        #expect(!perform(.decrement))
        #expect(value.value == 1, "without onRemove, the lowest quantity stays")
        var removed = 0
        #expect(!perform(.decrement) { removed += 1 })
        #expect(removed == 0, "a step never removes the line, even where the app removes it")
        #expect(!perform(.remove) { removed += 1 }, "a remove is no step")
        #expect(removed == 1)
        #expect(value.value == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "incremented source=button"),
            LogCoverageTests.Written(.warning, "atMaximum"),
            LogCoverageTests.Written(.info, "decremented source=button"),
            LogCoverageTests.Written(.warning, "atMinimum"),
            LogCoverageTests.Written(.warning, "atMinimum"),
            LogCoverageTests.Written(.info, "removeTapped source=button")
        ])
    }

    @Test("A VoiceOver swipe down at the lowest quantity keeps the line; only the named Remove action removes it")
    func swipeDownNeverRemoves() throws {
        let log = ComponentLog()
        var removed = 0
        let drawn = DrawnAccessibility(QuantityStepper(value: .constant(1), in: 1...10) { removed += 1 }.log(log.log))
        try drawn.adjust(.decrement)
        #expect(removed == 0)
        try drawn.performAction(named: "Remove")
        #expect(removed == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.warning, "atMinimum"),
            LogCoverageTests.Written(.info, "removeTapped source=accessibility")
        ])
    }

    @Test("While the app updates it, every action waits, VoiceOver hears In progress, and the start is announced")
    func updating() {
        let log = ComponentLog()
        let value = HeldValue(4)
        var removed = 0
        let rules = QuantityStepperRules(range: 1...10, isUpdating: true) { removed += 1 }
        let events = QuantityStepperEvents(log: log.log)
        for action in [QuantityStepperAction.increment, .decrement, .remove] {
            #expect(!rules.perform(action, source: .accessibility, value: value.binding, events: events))
        }
        #expect(value.value == 4)
        #expect(removed == 0)
        let refused = LogCoverageTests.Written(.warning, "refused reason=updating")
        #expect(log.written == [refused, refused, refused])
        let updating = QuantityStepperLook.valueAccessibility(value: 4, canRemove: true, isUpdating: true)
        #expect(AccessibilityWords(updating).value == "In progress")
        let applied = AppliedAccessibilityReading.values(
            in: QuantityStepper(value: .constant(4), in: 1...10, isUpdating: true) {}
        )
        #expect(applied.contains(updating))
        let heard = HeardAnnouncements()
        let changes = ComponentLog()
        let changeEvents = QuantityStepperEvents(log: changes.log)
        QuantityStepperLook.updatingChanged(
            true,
            events: changeEvents,
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        )
        QuantityStepperLook.updatingChanged(
            false,
            events: changeEvents,
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        )
        #expect(heard.words == ["In progress"])
        #expect(changes.written == [
            LogCoverageTests.Written(.debug, "updating isOn=true"),
            LogCoverageTests.Written(.debug, "updating isOn=false")
        ])
    }

    @Test("Holding the minus or the plus repeats it; holding the trash can removes the line once")
    func repeats() {
        #expect(QuantityStepperLook.repeats(.increment))
        #expect(QuantityStepperLook.repeats(.decrement))
        #expect(!QuantityStepperLook.repeats(.remove))
    }

    @Test("The number is as wide as the range's widest, so the buttons never move as it changes")
    func steadyWidth() throws {
        func width(_ value: Int, in range: ClosedRange<Int>) throws -> Int {
            try #require(OffscreenDrawing.image(of: QuantityStepper(value: .constant(value), in: range).theme(.solid)))
                .width
        }
        let narrow = try [1, 5, 9, 10].map { try width($0, in: 1...10) }
        #expect(Set(narrow).count == 1, "\(narrow)")
        #expect(try width(1, in: 1...1_000) == width(1_000, in: 1...1_000))
        #expect(try width(1, in: 1...1_000) > width(1, in: 1...10), "room for the widest number")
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
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let palette = family.theme.palette(for: .light)
        let trash = ButtonColors.colors(.borderless, tone: .danger, isEnabled: true, in: palette).label
        try ComponentDirection.expect(
            trash,
            isLeading: true,
            in: QuantityStepper(value: .constant(1), in: 1...10) {},
            family: family,
            direction: direction
        )
    }

    @Test(
        "The number draws in the script's own digits, inside a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // On a narrow phone, so a stepper that outgrew it at the largest size fails.
        try ComponentScripts.expectNativeDigits(
            QuantityStepper(value: .constant(7), in: 1...10) {},
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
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

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct QuantityStepperHapticTests {
    /// The haptic played on every change of the quantity, so a quantity the app set, such as one it brought from
    /// another device or lowered to the stock left, buzzed with no touch.
    @Test("A step a person takes plays the haptic, as VoiceOver's swipe takes one; a quantity the app sets, none")
    func hapticFollowsThePerson() async throws {
        let quantity = HeldValue(2)
        func stepper(_ value: Int) -> some View {
            quantity.value = value
            return QuantityStepper(value: quantity.binding, in: 1...10)
        }
        let drawn = DrawnAccessibility(stepper(2))
        #expect(drawn.appliedHaptics == [.selection])
        drawn.show(stepper(5))
        drawn.show(stepper(3))
        #expect(drawn.playedHaptics.isEmpty, "the app set the quantity, then set it again: nothing a person did")
        try drawn.adjust(.increment)
        await settle()
        drawn.draw()
        #expect(quantity.value == 4)
        #expect(drawn.playedHaptics == [.selection], "the person's own step")
        quantity.value = 10
        drawn.draw()
        try drawn.adjust(.increment)
        await settle()
        drawn.draw()
        #expect(drawn.playedHaptics == [.selection], "a step refused at the highest quantity takes none, so plays none")
    }
}
