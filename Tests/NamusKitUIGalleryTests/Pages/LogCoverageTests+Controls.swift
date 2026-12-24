import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the samples of the controls, layout and overlays writes, as ``duty(of:)`` asks; the gallery draws
    /// these samples with `ControlSampleView`.
    static func controlDuty(of sample: ControlSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .legibilityScrim:
            .silent(.legibilityScrim)
        case .concealed, .concealedText:
            .writes(.concealed)
        case .flowStack, .flowStackCentered:
            .silent(.flowStack)
        case .sliderThumb:
            .silent(.sliderThumb)
        case .filledTrack, .slider:
            .silent(.filledTrack)
        case .swatch, .swatchDisabled, .swatchPattern:
            .silent(.swatch)
        case .symbolToggle, .symbolToggleDisabled:
            .writes(.symbolToggle)
        case .capacityGauge:
            .silent(.capacityGauge)
        case .ringGauge, .ringGaugeOutOf:
            .silent(.ringGauge)
        case .buttonLoading:
            .silent(.buttonLoading)
        case .codeCharacterBox:
            .silent(.codeCharacterBox)
        case .segmentedRing, .segmentedRingDifferentiated:
            .silent(.segmentedRing)
        case .ringProgress, .ringProgressIndeterminate, .ringProgressDisabled, .ringProgressOnFill:
            .silent(.ringProgress)
        case .selectionMarkToggle, .selectionMarkToggleDisabled:
            .writes(.selectionMarkToggle)
        case .selectionMarkToggleMixed:
            .writes(.selectionMarkToggle)
        case .scoreGauge:
            .silent(.ringGauge)
        case .disabledReason:
            .writes(.disabledReason)
        case .overflowMenu:
            .writes(.overflowMenu)
        }
    }
}

extension LogCoverageTests {
    // MARK: - Driving the controls, layout and overlays, as ``drive(_:into:)`` asks

    static func driveConcealed(_ log: Log) -> [Written] {
        func concealed(_ isConcealed: Bool) -> some View {
            Text(verbatim: appText)
                .concealed(isConcealed, label: Text(verbatim: appText))
                .log(log)
        }
        let stage = Stage(concealed(true))
        stage.show(concealed(false))
        stage.show(concealed(true))
        return [
            Written(.debug, "concealment from=concealed to=shown"),
            Written(.debug, "concealment from=shown to=concealed")
        ]
    }

    static func driveDisabledReason(_ log: Log) -> [Written] {
        func button(reason: String?) -> some View {
            Button(appText) {}
                .disabledReason(reason.map { Text(verbatim: $0) })
                .log(log)
        }
        // It appears with a reason, which is lifted, then given again: two reasons shown.
        let stage = Stage(button(reason: appText))
        stage.show(button(reason: nil))
        stage.show(button(reason: appText))
        return [Written(.debug, "shown"), Written(.debug, "shown")]
    }

    /// Draws an ``OverflowMenu`` whose items carry the app's text, then chooses the first through the seam its items
    /// call, and returns what it writes: the item's place, never its words or identifier.
    static func driveOverflowMenu(_ log: Log) -> [Written] {
        let items = [
            MenuAction(id: appText, appText, systemImage: appText) {},
            MenuAction(id: "second", appText, role: .destructive) {}
        ]
        _ = Stage(OverflowMenu(appText, items: items).log(log))
        OverflowMenuLook.choose(appText, in: items, events: OverflowMenuEvents(log: log))
        return [Written(.info, "menuItemChosen index=0")]
    }

    static func driveSymbolToggle(_ log: Log) -> [Written] {
        func toggle(isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: appText) }
                .toggleStyle(.symbol(appText))
                .log(log)
        }
        let stage = Stage(toggle(isOn: false))
        stage.show(toggle(isOn: true))
        stage.show(toggle(isOn: false))
        ToggleEvents(log: log, category: SymbolToggle.category).toggle(.constant(false))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false"),
            Written(.info, "toggled isOn=true")
        ]
    }

    static func driveSelectionMarkToggle(_ log: Log) -> [Written] {
        func toggle(isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: appText) }
                .toggleStyle(.selectionMark)
                .log(log)
        }
        let stage = Stage(toggle(isOn: false))
        stage.show(toggle(isOn: true))
        stage.show(toggle(isOn: false))
        // Over several values, as "Select all" is: mixed while some of them are on, then all off.
        func selectAll(_ chosen: [Bool]) -> some View {
            Toggle(sources: chosen.map { Binding.constant($0) }, isOn: \.self) { Text(verbatim: appText) }
                .toggleStyle(.selectionMark)
                .log(log)
        }
        let lines = Stage(selectAll([false, false]))
        lines.show(selectAll([true, false]))
        lines.show(selectAll([false, false]))
        ToggleEvents(log: log, category: SelectionMarkToggle.category).toggle(.constant(true))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false"),
            Written(.debug, "changed isOn=false isMixed=true"),
            Written(.debug, "changed isOn=false"),
            Written(.info, "toggled isOn=false")
        ]
    }
}
