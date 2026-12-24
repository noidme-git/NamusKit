import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the gesture modifiers' samples, drawn left to right: each modifier's own value
    /// in the state the sample shows.
    static func gestureReading(of sample: GestureSample) -> Reading {
        switch sample {
        case .edgeSwipeAction, .edgeSwipeActionDragging, .edgeSwipeActionArmed:
            .gesture(EdgeSwipeLook.accessibility(label: Text(verbatim: "Reply"), isEnabled: true))
        case .edgeSwipeActionTrailing:
            .gesture(EdgeSwipeLook.accessibility(label: Text(verbatim: "Archive"), isEnabled: true))
        case .selectableRow:
            .gesture(SelectableRowLook.accessibility(isSelecting: false, isSelected: false))
        case .selectableRowSelecting:
            .gesture(SelectableRowLook.accessibility(isSelecting: true, isSelected: false))
        case .selectableRowTicked:
            .gesture(SelectableRowLook.accessibility(isSelecting: true, isSelected: true))
        case .snapsToCorners:
            .gesture(CornerSnap.accessibility(resting: .bottomTrailing, allowed: .all, layoutDirection: .leftToRight))
        case .snapsToCornersTop:
            .gesture(CornerSnap.accessibility(resting: .topLeading, allowed: .top, layoutDirection: .leftToRight))
        case .snapsToCornersFree:
            .gesture(CornerSnap.accessibility(resting: nil, allowed: .all, layoutDirection: .leftToRight))
        case .holdAction:
            .gesture(HoldLook.accessibility(label: Text(verbatim: "Send alert"), isEnabled: true))
        }
    }
}
