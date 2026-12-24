import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the feedback samples.
    static func feedbackReading(of sample: FeedbackSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .toast:
            .element(ToastLook.wordsAccessibility)
        case .toastWithAction:
            // Its words read with Dismiss (ToastTests.controls); its button reads by its own title.
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .toastWithLeading:
            .element(ToastLook.wholeAccessibility)
        case .swipeActionBar:
            .control(
                name: IconButton(
                    title: SwipeActionBarLook.title(of: .undo),
                    systemImage: SwipeActionBarLook.symbol(of: .undo),
                    style: .floating,
                    role: nil
                ) {}
                .accessibility,
                target: ButtonChromeLook.labelAccessibility
            )
        case .swipeActionBarCounted:
            .element(SwipeActionBarLook.buttonAccessibility(quota: .limited(remaining: 3), effectProgress: nil))
        case .histogramRow:
            histogram("5 ★", fraction: 0.67, count: 812, isSelected: false, isInteractive: true)
        case .histogramRowSelected:
            histogram("4 ★", fraction: 0.21, count: 254, isSelected: true, isInteractive: true)
        case .histogramRowEmpty:
            histogram("1 ★", fraction: 0, count: 0, isSelected: false, isInteractive: false)
        case .swipeActionBarBoosted:
            .element(SwipeActionBarLook.buttonAccessibility(quota: .unlimited, effectProgress: 0.4))
        case .cardStack:
            // One element for the deck, read as its top card, with the deck's meanings as actions.
            .element(CardStackLook.deckAccessibility(
                directions: [.left: .pass, .right: .like],
                hasCard: true,
                canUndo: false
            ))
        case .cardStackEmpty:
            .addsNothing("An empty deck shows only the app's own view for it, read as the app made it.")
        }
    }

    /// A histogram row's one element, titled `title`: a button where people act on it, read by its words and its
    /// count and share.
    private static func histogram(
        _ title: String,
        fraction: Double,
        count: Int,
        isSelected: Bool,
        isInteractive: Bool
    ) -> Reading {
        let accessibility = HistogramRowLook.accessibility(
            title: Text(verbatim: title),
            value: HistogramRowLook.value(count: count, noun: nil, fraction: fraction),
            isSelected: isSelected,
            isInteractive: isInteractive
        )
        return isInteractive
            ? .control(name: accessibility, target: ButtonChromeLook.labelAccessibility)
            : .element(accessibility)
    }
}
