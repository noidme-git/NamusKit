import SwiftUI

/// The samples of the molecules people choose and adjust with: the quantity stepper, the range slider, the chip group,
/// the filter token, the sort menu, a poll's options, suggestion chips and the hold-to-confirm button.
enum InputSample: String, CaseIterable {
    case quantityStepper
    case quantityStepperAtMinimum
    case quantityStepperUpdating
    case rangeSlider
    case rangeSliderSingle
    case chipGroup
    case chipGroupScrolling
    case filterToken
    case sortMenu
    case pollOptionRow
    case pollOptionRowResults
    case suggestionChips
    case holdToConfirmButton
}

/// One of the input molecules' samples, drawn with the theme above it.
struct InputSampleView: View {
    let sample: InputSample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    static let interests = ["Hiking", "Jazz", "Cooking", "Travel", "Photography"].map {
        FilterFacet.Option(id: $0, title: Text(verbatim: $0))
    }
    static let sizes = ["S", "M", "L", "XL"].map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) }
    static let orders = [
        SortMenu.Option(id: "relevance", title: Text(verbatim: "Relevance")),
        SortMenu.Option(id: "priceAscending", title: Text(verbatim: "Price: low to high"))
    ]
    private static let rowWidth: CGFloat = 280
    static let replies = ["Is this still available?", "Can you do ₹500?", "Where can we meet?"]

    var body: some View {
        switch sample {
        case .quantityStepper:
            QuantityStepper(value: .constant(2), in: 1...10) {}
        case .quantityStepperAtMinimum:
            QuantityStepper(value: .constant(1), in: 1...10) {}
        case .quantityStepperUpdating:
            QuantityStepper(value: .constant(3), in: 1...10, isUpdating: true)
        case .rangeSlider:
            RangeSlider(
                Text(verbatim: "Price"),
                value: .constant(1_000...5_000),
                in: 0...10_000,
                step: 100,
                format: .currency(code: "INR")
            )
            .frame(width: Self.rowWidth)
        case .rangeSliderSingle:
            RangeSlider(Text(verbatim: "Distance"), value: .constant(25), in: 1...100, format: .number)
                .frame(width: Self.rowWidth)
        case .chipGroup:
            ChipGroup(
                Text(verbatim: "Interests"),
                options: Self.interests,
                selection: .constant(["Jazz", "Travel"]),
                limit: 3
            )
            .frame(width: Self.rowWidth)
        case .chipGroupScrolling:
            ChipGroup(
                Text(verbatim: "Size"),
                options: Self.sizes,
                selection: .constant("M"),
                layout: .scrolling
            )
            .frame(width: Self.rowWidth)
        case .filterToken:
            FilterToken(Text(verbatim: "Red"), id: "colour.red") {}
        case .sortMenu:
            SortMenu(options: Self.orders, selection: .constant("relevance"))
        case .pollOptionRow:
            PollOptionRow(PollOption(id: "tea", title: Text(verbatim: "Tea")), total: 0, index: 0) {}
                .frame(width: Self.rowWidth)
        case .pollOptionRowResults:
            PollOptionRow(
                PollOption(id: "tea", title: Text(verbatim: "Tea"), voteCount: 4, isChosen: true),
                total: 10,
                index: 0
            ) {}
            .frame(width: Self.rowWidth)
        case .suggestionChips:
            SuggestionChips(Self.replies) { _ in }
                .frame(width: Self.rowWidth)
        case .holdToConfirmButton:
            HoldToConfirmButton(
                String("Delete account"),
                tone: .danger,
                confirmationTitle: Text(verbatim: "Delete your account?")
            ) {}
        }
    }
}
