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

/// A checkbox toggle over several values, as `Toggle(sources:isOn:)` makes "Select all": mixed while some are on and
/// some off.
@MainActor
struct SelectionMarkToggleMixedTests {
    /// The values a "Select all" stands for, which a test changes as an app would.
    @MainActor
    final class Lines {
        var chosen: [Bool]

        init(_ chosen: [Bool]) {
            self.chosen = chosen
        }

        var bindings: [Binding<Bool>] {
            chosen.indices.map { index in
                Binding(get: { self.chosen[index] }, set: { self.chosen[index] = $0 })
            }
        }
    }

    @Test("It draws the mixed mark while SwiftUI says it's mixed, whose isOn is then false; else on or off")
    func selection() {
        #expect(SelectionMarkToggleLook.selection(isOn: false, isMixed: true) == .mixed)
        #expect(SelectionMarkToggleLook.selection(isOn: true, isMixed: false) == .selected)
        #expect(SelectionMarkToggleLook.selection(isOn: false, isMixed: false) == .unselected)
    }

    @Test("VoiceOver reads a mixed toggle as a toggle, by its own label, not selected, with \"Mixed\" as its value")
    func reading() {
        let mixed = SelectionMarkToggleLook.accessibility(isOn: false, isMixed: true)
        #expect(mixed.label == .own)
        #expect(mixed.traits == .isToggle)
        #expect(mixed.englishValue == "Mixed")
        #expect(
            mixed.activation == ViewAccessibility.ActionValue(SelectionMarkToggleLook.Action.toggle),
            "a tap's own action, as while it's on or off"
        )
        #expect(SelectionMarkToggleLook.accessibility(isOn: true, isMixed: false)
            == SelectionMarkToggleLook.accessibility(isOn: true))
        #expect(SelectionMarkToggleLook.accessibility(isOn: false, isMixed: false)
            == SelectionMarkToggleLook.accessibility(isOn: false))
    }

    @Test("Drawn over values some of which are on, it reads as mixed; all on, it reads as on")
    func drawn() {
        let lines = Lines([true, false, true])
        func applied() -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(
                in: Toggle(sources: lines.bindings, isOn: \.self) { Text(verbatim: "Select all") }
                    .toggleStyle(.selectionMark)
            )
        }
        #expect(applied().contains(SelectionMarkToggleLook.accessibility(isOn: false, isMixed: true)))
        lines.chosen = [true, true, true]
        #expect(applied().contains(SelectionMarkToggleLook.accessibility(isOn: true)))
    }

    /// The haptic played on each change of the mark, so ticking one row under "Select all" played the row's haptic
    /// and a second one as "Select all" turned mixed, in the same tap. A haptic can't be felt off a device, so the
    /// check reads what the style triggers it on.
    @Test("Its haptic plays for a person's own tap, never for a change the app makes, mixed or not")
    func hapticFollowsThePerson() throws {
        let path = "Molecules/Controls/SelectionMarkToggleStyle.swift"
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        let code = KitSources.code(of: file.text)
        #expect(code.contains(".haptic(.selection, trigger: turns)"), "the person's turns trigger it")
        #expect(!code.contains(".haptic(.selection, trigger: selection)"), "not the mark, which the app also moves")
        #expect(!code.contains(".haptic(.selection, trigger: isOn)"), "nor the value, which the app also sets")
    }

    @Test("Its log's change says when it turns mixed; on and off are written as before")
    func logsMixed() {
        let log = ComponentLog()
        func toggle(_ chosen: [Bool]) -> some View {
            Toggle(sources: chosen.map { Binding.constant($0) }, isOn: \.self) { Text(verbatim: "Select all") }
                .toggleStyle(.selectionMark)
                .log(log.log)
        }
        let stage = Stage(toggle([true, true]))
        stage.show(toggle([true, false]))
        stage.show(toggle([true, true]))
        stage.show(toggle([false, false]))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "changed isOn=false isMixed=true"),
            LogCoverageTests.Written(.debug, "changed isOn=true"),
            LogCoverageTests.Written(.debug, "changed isOn=false")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Select") })
    }
}
