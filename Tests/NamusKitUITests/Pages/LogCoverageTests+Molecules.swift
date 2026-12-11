import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the input molecules' samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `InputSampleView`.
    static func inputDuty(of sample: InputSample) -> Duty {
        switch sample {
        case .quantityStepper, .quantityStepperAtMinimum, .quantityStepperUpdating:
            .writes(.quantityStepper)
        case .rangeSlider, .rangeSliderSingle:
            .writes(.rangeSlider)
        case .chipGroup, .chipGroupScrolling:
            .writes(.chipGroup)
        case .filterToken:
            .writes(.filterToken)
        case .sortMenu:
            .writes(.sortMenu)
        }
    }

    /// What one of the display molecules' samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `DisplaySampleView`.
    static func displayDuty(of sample: DisplaySample) -> Duty {
        switch sample {
        case .priceLabel, .priceLabelDiscounted, .priceLabelUnavailable:
            .silent(.priceLabel)
        case .ratingIndicator, .ratingIndicatorCompact, .ratingIndicatorEmpty:
            .silent(.ratingIndicator)
        case .loadedImage, .loadedImageConcealed:
            .writes(.loadedImage)
        case .emptyStateFailure:
            .writes(.emptyState)
        case .actionBar, .actionBarLoading:
            .writes(.actionBar)
        }
    }
}

/// Where a log test keeps a value a molecule's binding reads and sets.
@MainActor
final class MoleculeValue<Value> {
    var value: Value

    init(_ value: Value) {
        self.value = value
    }

    /// A binding to the value.
    var binding: Binding<Value> {
        Binding(get: { self.value }, set: { self.value = $0 })
    }
}

extension LogCoverageTests {
    // MARK: - Driving the molecules, as ``drive(_:into:)`` asks

    static func driveQuantityStepper(_ log: Log) -> [Written] {
        func stepper(_ value: Int, isUpdating: Bool = false) -> some View {
            QuantityStepper(value: .constant(value), in: 1...10, isUpdating: isUpdating) {}.log(log)
        }
        // The app changing the quantity, then updating it.
        let stage = Stage(stepper(2))
        stage.show(stepper(3))
        stage.show(stepper(3, isUpdating: true))
        stage.show(stepper(3))
        // VoiceOver's swipes and its Remove action, run on the drawn number as VoiceOver runs them. The minus, plus
        // and trash can are system buttons, which nothing off screen can tap; they call the same rules, with
        // `source: .button`, which QuantityStepperTests checks.
        try? DrawnAccessibility(stepper(3)).adjust(.increment)
        try? DrawnAccessibility(stepper(10)).adjust(.increment)
        try? DrawnAccessibility(stepper(5)).adjust(.decrement)
        try? DrawnAccessibility(stepper(1)).adjust(.decrement)
        try? DrawnAccessibility(stepper(1)).performAction(named: "Remove")
        try? DrawnAccessibility(stepper(4, isUpdating: true)).adjust(.increment)
        return [
            Written(.debug, "value n=3"),
            Written(.debug, "updating isOn=true"),
            Written(.debug, "updating isOn=false"),
            Written(.info, "incremented source=accessibility"),
            Written(.warning, "atMaximum"),
            Written(.info, "decremented source=accessibility"),
            Written(.warning, "atMinimum"),
            Written(.info, "removeTapped source=accessibility"),
            Written(.warning, "refused reason=updating")
        ]
    }

    static func driveRangeSlider(_ log: Log) -> [Written] {
        func slider(_ range: ClosedRange<Double>) -> some View {
            RangeSlider(appText, value: .constant(range), in: 0...10_000, step: 100, format: .number).log(log)
        }
        // Drawing it, and the app changing its range, writes nothing: only a person moving a thumb.
        let stage = Stage(slider(1_000...5_000))
        stage.show(slider(2_000...5_000))
        // VoiceOver's swipes, run on the drawn thumbs as VoiceOver runs them. A drag and the arrow keys need a screen;
        // RangeSliderTests checks the pure steps they take, the drag's in both directions.
        try? DrawnAccessibility(slider(1_000...5_000)).adjust(.increment) {
            AccessibilityWords($0).label?.hasSuffix("minimum") == true
        }
        try? DrawnAccessibility(
            RangeSlider(appText, value: .constant(25.0), in: 1...100, format: .number).log(log)
        ).adjust(.decrement)
        return [
            Written(.info, "adjusted thumb=lower source=accessibility"),
            Written(.debug, "settled lowerBand=1 upperBand=3"),
            Written(.info, "adjusted thumb=value source=accessibility"),
            Written(.debug, "settled band=1")
        ]
    }

    static func driveChipGroup(_ log: Log) -> [Written] {
        let options = ["Hiking", "Jazz", "Travel"].map { FilterFacet.Option(id: $0, title: Text(verbatim: appText)) }
        func group(_ chosen: Set<String>) -> some View {
            ChipGroup(appText, options: options, selection: .constant(chosen), limit: 2).log(log)
        }
        let stage = Stage(group(["Jazz"]))
        stage.show(group(["Jazz", "Travel"]))
        // Each chip is a system toggle, which nothing off screen can toggle: its binding sets the selection through
        // ChipGroupSelection, run here as the binding runs it.
        let chosen = MoleculeValue<Set<String>>(["Jazz", "Travel"])
        let selection = ChipGroupSelection.multiple(chosen.binding, limit: 2)
        let events = ChipGroupEvents(log: log)
        selection.set("Hiking", isOn: true, options: options, events: events, index: 0)
        selection.set("Jazz", isOn: false, options: options, events: events, index: 1)
        return [
            Written(.debug, "selectionCount count=2"),
            Written(.warning, "limitReached limit=2"),
            Written(.info, "chipToggled index=1 isOn=false")
        ]
    }

    static func driveFilterToken(_ log: Log) -> [Written] {
        _ = Stage(FilterToken(appText, id: appText) {}.log(log))
        // Its remove button is a system button, which nothing off screen can tap: it removes through
        // FilterTokenLook, run here as the button runs it.
        let events = FilterTokenEvents(log: log)
        FilterTokenLook.remove(id: appText, events: events) {}
        FilterTokenLook.remove(id: nil, events: events) {}
        return [
            Written(.info, "removed facet=<redacted>"),
            Written(.info, "removed")
        ]
    }

    static func driveSortMenu(_ log: Log) -> [Written] {
        let options = ["relevance", "newest"].map { SortMenu.Option(id: $0, title: Text(verbatim: appText)) }
        func menu(_ chosen: String) -> some View {
            SortMenu(options: options, selection: .constant(chosen)).log(log)
        }
        let stage = Stage(menu("relevance"))
        stage.show(menu("newest"))
        // Its `opened` entry is written as the platform builds the open menu, which a drawing off screen never does:
        // no test here can open it, so `opened` goes untested off screen. Its picker is a system control, which
        // nothing off screen can choose in: its binding chooses through SortMenuLook, run here as the binding runs it.
        SortMenuLook.choose(
            "relevance",
            in: options,
            selection: MoleculeValue("newest").binding,
            events: SortMenuEvents(log: log)
        )
        return [
            Written(.debug, "selection index=1"),
            Written(.info, "chosen index=0")
        ]
    }

    static func driveLoadedImage(_ log: Log) -> [Written] {
        // Its loads run in a task, which a drawing off screen may or may not start, and start again as its frame
        // settles: drawn hidden, it loads nothing and writes nothing either way. LoadedImageTests drives the loads.
        // Its retry is a system button, which nothing off screen can tap: it retries through LoadedImageLook, run here
        // as the button runs it.
        _ = Stage(LoadedImage(nil).log(log))
        LoadedImageLook.retry(attempt: MoleculeValue(0).binding, events: LoadedImageEvents(log: log))
        return [Written(.info, "retryTapped")]
    }

    static func driveActionBar(_ log: Log) -> [Written] {
        func bar(isLoading: Bool) -> some View {
            ActionBar(isLoading: isLoading, primary: BarAction(appText) {}) {
                Text(verbatim: appText)
            }
            .log(log)
        }
        let stage = Stage(bar(isLoading: false))
        stage.show(bar(isLoading: true))
        stage.show(bar(isLoading: false))
        // Its actions are system buttons, which nothing off screen can tap: they tap through ActionBarLook, run here as
        // the buttons run it.
        let events = ActionBarEvents(log: log)
        ActionBarLook.tap(BarAction(appText) {}, kind: .primary, events: events)
        ActionBarLook.tap(BarAction(appText) {}, kind: .secondary, events: events)
        return [
            Written(.debug, "loading isOn=true"),
            Written(.debug, "loading isOn=false"),
            Written(.info, "primaryTapped"),
            Written(.info, "secondaryTapped")
        ]
    }
}
