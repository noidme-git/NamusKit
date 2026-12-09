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
        func stepper(_ value: Int) -> some View {
            QuantityStepper(value: .constant(value), in: 1...10) {}.log(log)
        }
        let stage = Stage(stepper(2))
        stage.show(stepper(3))
        let events = QuantityStepperEvents(log: log)
        func perform(_ action: QuantityStepperAction, at value: Int, source: InputSource) {
            QuantityStepperState.perform(
                action,
                source: source,
                value: MoleculeValue(value).binding,
                range: 1...10,
                step: 1,
                onRemove: {},
                events: events
            )
        }
        perform(.increment, at: 3, source: .button)
        perform(.increment, at: 10, source: .accessibility)
        perform(.decrement, at: 5, source: .button)
        perform(.decrement, at: 1, source: .accessibility)
        return [
            Written(.debug, "changed value=3"),
            Written(.info, "incremented source=button"),
            Written(.warning, "atMaximum"),
            Written(.info, "decremented source=button"),
            Written(.info, "removeTapped source=accessibility")
        ]
    }

    static func driveRangeSlider(_ log: Log) -> [Written] {
        func slider(_ range: ClosedRange<Double>) -> some View {
            RangeSlider(appText, value: .constant(range), in: 0...10_000, step: 100, format: .number).log(log)
        }
        // Drawing it, and the app changing its range, writes nothing: only a person moving a thumb.
        let stage = Stage(slider(1_000...5_000))
        stage.show(slider(2_000...5_000))
        let events = RangeSliderEvents(log: log)
        let range = MoleculeValue(1_000.0...5_000.0)
        RangeSliderLook.step(
            .lower,
            by: 1,
            source: .accessibility,
            selection: .range(range.binding),
            scale: SliderScale(bounds: 0...10_000, step: 100),
            events: events
        )
        RangeSliderLook.step(
            .value,
            by: -1,
            source: .keyboard,
            selection: .single(MoleculeValue(25.0).binding),
            scale: SliderScale(bounds: 1...100, step: 1),
            events: events
        )
        return [
            Written(.info, "adjusted thumb=lower source=accessibility"),
            Written(.debug, "settled lowerBand=1 upperBand=3"),
            Written(.info, "adjusted thumb=value source=keyboard"),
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
        let chosen = MoleculeValue<Set<String>>(["Jazz", "Travel"])
        let selection = ChipGroupSelection.multiple(chosen.binding, limit: 2)
        let events = ChipGroupEvents(log: log)
        selection.set("Hiking", isOn: true, options: options, events: events, index: 0)
        selection.set("Jazz", isOn: false, options: options, events: events, index: 1)
        return [
            Written(.debug, "selection count=2"),
            Written(.warning, "limitReached limit=2"),
            Written(.info, "toggled index=1 isOn=false")
        ]
    }

    static func driveFilterToken(_ log: Log) -> [Written] {
        _ = Stage(FilterToken(appText, id: appText) {}.log(log))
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
        let events = SortMenuEvents(log: log)
        // The menu writes its opening as the platform builds it, which a drawing off screen never does.
        events.opened()
        SortMenuLook.choose("relevance", in: options, selection: MoleculeValue("newest").binding, events: events)
        return [
            Written(.debug, "changed index=1"),
            Written(.info, "opened"),
            Written(.info, "chosen index=0")
        ]
    }

    static func driveLoadedImage(_ log: Log) -> [Written] {
        // Its loads run in a task, which a drawing off screen doesn't start: LoadedImageTests drives them.
        _ = Stage(LoadedImage(ImageReference(id: appText, accessibilityLabel: Text(verbatim: appText))).log(log))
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
