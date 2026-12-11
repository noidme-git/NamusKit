import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the input molecules' samples.
    static func inputReading(of sample: InputSample) -> Reading {
        switch sample {
        case .quantityStepper:
            .element(QuantityStepperLook.valueAccessibility(value: 2, canRemove: true))
        case .quantityStepperAtMinimum:
            .element(QuantityStepperLook.valueAccessibility(value: 1, canRemove: true))
        case .quantityStepperUpdating:
            .element(QuantityStepperLook.valueAccessibility(value: 3, canRemove: false, isUpdating: true))
        case .rangeSlider:
            .element(RangeSliderLook.thumbAccessibility(
                .lower,
                title: Text(verbatim: "Price"),
                value: 1_000,
                format: FloatingPointFormatStyle<Double>.Currency(code: "INR")
            ))
        case .rangeSliderSingle:
            .element(RangeSliderLook.thumbAccessibility(
                .value,
                title: Text(verbatim: "Distance"),
                value: 25,
                format: FloatingPointFormatStyle<Double>.number
            ))
        case .chipGroup:
            .element(ChipGroupLook.accessibility(title: Text(verbatim: "Interests")))
        case .chipGroupScrolling:
            .element(ChipGroupLook.accessibility(title: Text(verbatim: "Size")))
        case .filterToken:
            .control(
                name: IconButton(
                    title: FilterTokenLook.removeName(Text(verbatim: "Red")),
                    otherNames: [FilterTokenLook.otherRemoveName(Text(verbatim: "Red"))],
                    systemImage: FilterTokenLook.removeSymbol,
                    style: .borderless,
                    role: nil
                ) {}.accessibility,
                target: ButtonChromeLook.labelAccessibility
            )
        case .sortMenu:
            .element(SortMenuLook.accessibility(chosen: Text(verbatim: "Relevance")))
        }
    }

    /// What VoiceOver gets from one of the display molecules' samples.
    static func displayReading(of sample: DisplaySample) -> Reading {
        switch sample {
        case .priceLabel, .priceLabelDiscounted:
            .element(PriceLabel.accessibility(isAvailable: true))
        case .priceLabelUnavailable:
            .element(PriceLabel.accessibility(isAvailable: false))
        case .ratingIndicator, .ratingIndicatorCompact:
            .element(RatingIndicatorLook.accessibility(DisplaySampleView.rating))
        case .ratingIndicatorEmpty:
            .element(RatingIndicatorLook.accessibility(RatingSummary(average: 0, count: 0)))
        case .loadedImage:
            .element(SkeletonAccessibility(isLoading: true).loading ?? .hidden)
        case .loadedImageConcealed:
            .element(ImagePlaceholder.Reason.concealed.accessibility(label: nil))
        case .emptyStateFailure:
            .system("ContentUnavailableView reads the title, description and the Try Again button, by its title")
        case .actionBar:
            .element(ActionBarLook.summaryAccessibility)
        case .actionBarLoading:
            .control(
                name: ActionBarLook.buttonAccessibility(isLoading: true),
                target: ButtonChromeLook.labelAccessibility
            )
        }
    }
}
