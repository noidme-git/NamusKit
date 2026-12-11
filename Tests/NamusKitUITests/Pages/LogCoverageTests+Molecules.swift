import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the progress molecules' samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ProgressSampleView`.
    static func progressDuty(of sample: ProgressSample) -> Duty {
        switch sample {
        case .pageIndicator, .pageIndicatorWindowed, .pageIndicatorSegments:
            .writes(.pageIndicator)
        case .countdown, .countdownEndingSoon, .countdownEnded:
            .writes(.countdown)
        case .stepProgress, .stepProgressFailed:
            .writes(.stepProgress)
        case .statusTimeline, .statusTimelineExpandable:
            .writes(.statusTimeline)
        }
    }

    /// What one of the content molecules' samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ContentSampleView`.
    static func contentDuty(of sample: ContentSample) -> Duty {
        switch sample {
        case .ratingPicker, .ratingPickerUnset, .ratingPickerDisabled:
            .writes(.ratingPicker)
        case .tagList, .tagListPlain:
            .silent(.tagList)
        case .sectionHeader, .sectionHeaderPlain:
            .writes(.sectionHeader)
        case .expandableText, .expandableTextExpanded:
            .writes(.expandableText)
        case .factRow, .factRowConcealed, .factRowEmphasized:
            // The row only draws; the concealment over a hidden value writes as it's hidden or shown.
            .writes(.concealed)
        }
    }

    /// Draws a ``RatingPicker`` the app changes, then rates and clears it through the seam its gestures and actions
    /// call, and returns what it writes.
    static func driveRatingPicker(_ log: Log) -> [Written] {
        func picker(_ rating: Int) -> some View {
            RatingPicker(appText, selection: .constant(rating), systemImage: appText).log(log)
        }
        let stage = Stage(picker(0))
        stage.show(picker(3))
        let events = RatingPickerEvents(log: log)
        RatingPicker.rate(.constant(3), to: 4, from: 3, source: .tap, events: events)
        RatingPicker.rate(.constant(4), to: 4, from: 4, source: .drag, events: events)
        RatingPicker.rate(.constant(4), to: 0, from: 4, source: .accessibility, events: events)
        return [
            Written(.debug, "valueChanged value=3"),
            Written(.info, "rated value=4 source=tap"),
            Written(.info, "cleared source=accessibility")
        ]
    }

    /// Draws a ``PageIndicator`` the app moves, then goes to pages through the seam its gestures and actions call, and
    /// returns what it writes.
    static func drivePageIndicator(_ log: Log) -> [Written] {
        func indicator(_ page: Int) -> some View {
            PageIndicator(count: 5, selection: .constant(page)).log(log)
        }
        let stage = Stage(indicator(0))
        stage.show(indicator(2))
        let events = PageIndicatorEvents(log: log)
        PageIndicator.go(.constant(2), to: 3, source: .tap, events: events)
        PageIndicator.go(.constant(3), to: 4, source: .scrub, events: events)
        PageIndicator.go(.constant(4), to: 1, source: .keyboard, events: events)
        return [
            Written(.debug, "pageChanged page=2"),
            Written(.info, "dotTapped page=3"),
            Written(.info, "scrubbed page=4"),
            Written(.info, "adjusted page=1 source=keyboard")
        ]
    }

    /// Steps titled with ``appText``: the first `done` complete, the next in `status`, the rest upcoming.
    static func appSteps(done: Int, next status: ProgressStep.Status, count: Int = 4) -> [ProgressStep] {
        (0..<count).map { index in
            let stepStatus: ProgressStep.Status = index < done ? .complete : index == done ? status : .upcoming
            return ProgressStep(
                id: "\(appText) \(index)",
                title: Text(verbatim: appText),
                detail: Text(verbatim: appText),
                date: AccessibilityCoverageTests.moment,
                status: stepStatus
            )
        }
    }

    /// Draws a ``StepProgress`` as its task moves on and fails, then goes back to a step through the seam its buttons
    /// call, and returns what it writes.
    static func driveStepProgress(_ log: Log) -> [Written] {
        func bar(_ steps: [ProgressStep]) -> some View {
            StepProgress(steps) { _ in }.log(log)
        }
        let stage = Stage(bar(appSteps(done: 1, next: .current)))
        stage.show(bar(appSteps(done: 2, next: .current)))
        stage.show(bar(appSteps(done: 2, next: .failed)))
        let steps = appSteps(done: 2, next: .failed)
        StepProgress.select(steps[0], at: 0, events: StepProgressEvents(log: log)) { _ in }
        return [
            Written(.debug, "currentChanged step=3 status=current"),
            Written(.debug, "currentChanged step=3 status=failed"),
            Written(.info, "stepTapped step=1")
        ]
    }

    /// Draws a ``StatusTimeline`` as its process moves on, then shows and hides a step's detail through the seam its
    /// buttons call, and returns what it writes.
    static func driveStatusTimeline(_ log: Log) -> [Written] {
        func timeline(_ steps: [ProgressStep]) -> some View {
            StatusTimeline(steps).log(log)
        }
        let stage = Stage(timeline(appSteps(done: 0, next: .current)))
        stage.show(timeline(appSteps(done: 1, next: .current)))
        let expanded = HeldValue<Set<ProgressStep.ID>>([])
        let events = StatusTimelineEvents(log: log)
        StatusTimeline.toggle(appText, at: 1, in: expanded.binding, events: events)
        StatusTimeline.toggle(appText, at: 1, in: expanded.binding, events: events)
        return [
            Written(.debug, "currentChanged step=2 status=current"),
            Written(.info, "expanded step=2"),
            Written(.info, "collapsed step=2")
        ]
    }

    /// Draws a ``SectionHeader`` and taps its action through the seam its button calls, and returns what it writes.
    static func driveSectionHeader(_ log: Log) -> [Written] {
        // Drawing it writes nothing; a tap goes through the seam its action calls.
        _ = Stage(SectionHeader(appText, count: 3, actionTitle: Text(verbatim: appText)) {}.log(log))
        SectionHeader.perform({}, events: SectionHeaderEvents(log: log))
        return [Written(.info, "actionTapped")]
    }

    /// Draws ``ExpandableText`` and shows its words whole and cuts them again through the seam its button calls, and
    /// returns what it writes.
    static func driveExpandableText(_ log: Log) -> [Written] {
        _ = Stage(ExpandableText(appText, collapsedLines: 1).log(log))
        let isExpanded = HeldValue(false)
        let events = ExpandableTextEvents(log: log)
        ExpandableText.toggle(isExpanded.binding, motion: .standard, events: events)
        ExpandableText.toggle(isExpanded.binding, motion: .standard, events: events)
        return [
            Written(.info, "expanded"),
            Written(.info, "collapsed")
        ]
    }
}

/// A value a test's binding reads and writes, as an app's state would hold it.
@MainActor
final class HeldValue<Value> {
    /// The value now.
    var value: Value

    /// Holds `value`.
    init(_ value: Value) {
        self.value = value
    }

    /// A binding to the value.
    var binding: Binding<Value> {
        Binding(get: { self.value }, set: { self.value = $0 })
    }
}
