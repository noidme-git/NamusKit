import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the progress molecules' samples.
    static func progressReading(of sample: ProgressSample) -> Reading {
        switch sample {
        case .pageIndicator:
            .control(name: PageIndicatorLook.accessibility(page: 1, count: 5), target: PositionInputLook.target)
        case .pageIndicatorWindowed:
            .control(name: PageIndicatorLook.accessibility(page: 6, count: 12), target: PositionInputLook.target)
        case .pageIndicatorSegments:
            .control(name: PageIndicatorLook.accessibility(page: 1, count: 4), target: PositionInputLook.target)
        case .countdown:
            countdown(secondsLeft: 3 * 60 * 60)
        case .countdownEndingSoon:
            countdown(secondsLeft: 30 * 60)
        case .countdownEnded:
            countdown(secondsLeft: -60)
        case .stepProgress:
            .element(StepProgressLook.accessibility(
                of: ProgressSampleView.checkout(failing: false)[1],
                at: 1,
                count: 4,
                isButton: false
            ))
        case .stepProgressFailed:
            .element(StepProgressLook.accessibility(
                of: ProgressSampleView.checkout(failing: true)[2],
                at: 2,
                count: 4,
                isButton: false
            ))
        case .statusTimeline:
            .element(StatusTimelineLook.accessibility(
                of: ProgressSampleView.order[1],
                isExpandable: false,
                isExpanded: true
            ))
        case .statusTimelineExpandable:
            .element(StatusTimelineLook.accessibility(
                of: ProgressSampleView.order[1],
                isExpandable: true,
                isExpanded: false
            ))
        }
    }

    /// What VoiceOver gets from one of the content molecules' samples.
    static func contentReading(of sample: ContentSample) -> Reading {
        switch sample {
        case .ratingPicker:
            ratingPicker(title: RatingPickerLook.defaultTitle, rating: 3)
        case .ratingPickerUnset:
            ratingPicker(title: .given(Text("Delivery")), rating: 0)
        case .ratingPickerDisabled:
            ratingPicker(title: RatingPickerLook.defaultTitle, rating: 4)
        case .tagList:
            .element(TagListLook.accessibility(highlightedCount: 2))
        case .tagListPlain:
            .element(TagListLook.accessibility(highlightedCount: 0))
        case .sectionHeader, .sectionHeaderPlain:
            .element(SectionHeaderLook.titleAccessibility)
        case .expandableText:
            .system("The words read themselves, whole, and the button that shows them is a button named by its words")
        case .expandableTextExpanded:
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .factRow, .factRowEmphasized:
            .element(FactRowLook.accessibility)
        case .factRowConcealed:
            .element(ConcealedLook.coverAccessibility(label: Text(ConcealedLook.hidden)))
        }
    }

    /// A rating picker of five stars named `title` at `rating`: the adjustable element, and the row inside it that
    /// takes the taps.
    static func ratingPicker(title: ViewAccessibility.Words, rating: Int) -> Reading {
        .control(
            name: RatingPickerLook.accessibility(title: title, rating: rating, maximum: 5),
            target: PositionInputLook.target
        )
    }
}
