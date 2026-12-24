@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the gesture modifiers' samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `GestureSampleView`. None writes: `edgeSwipeAction` and `holdAction` run the app's action, telling it the
    /// ``ActionSource``, and the app writes what it did and where it came from; `selectableRow` and `snapsToCorners`
    /// change the binding the app gives, and the app writes the count ticked or the corner.
    static func gestureDuty(of sample: GestureSample) -> Duty {
        switch sample {
        case .edgeSwipeAction, .edgeSwipeActionDragging, .edgeSwipeActionArmed, .edgeSwipeActionTrailing,
             .selectableRow, .selectableRowSelecting, .selectableRowTicked, .snapsToCorners, .snapsToCornersTop,
             .snapsToCornersFree, .holdAction:
            .silent(.gestureModifiers)
        }
    }
}
