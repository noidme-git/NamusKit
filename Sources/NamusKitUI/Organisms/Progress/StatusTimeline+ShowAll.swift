import SwiftUI

/// Which steps a collapsed timeline hides, and what showing all of them does: pure value code, except
/// ``showAll(_:revealing:motion:events:)``, which writes it.
extension StatusTimelineLook {
    /// How many of `steps`, oldest first, are hidden: those older than the newest `collapsedCount` reached, until a
    /// person shows all. The steps still to come always show, as does every step before any is reached; a count below
    /// one hides every step reached, never fewer.
    static func hiddenCount(of steps: [ProgressStep], collapsedCount: Int?, isShowingAll: Bool) -> Int {
        guard let collapsedCount, !isShowingAll, let latest = latest(of: steps) else { return 0 }
        return max(latest.index + 1 - max(collapsedCount, 0), 0)
    }

    /// The step VoiceOver moves to once "Show all" reveals the older steps: the oldest, the first revealed, since the
    /// button that held the focus goes; nil where none was hidden.
    static func firstRevealed(_ steps: [ProgressStep], collapsedCount: Int?) -> ProgressStep.ID? {
        hiddenCount(of: steps, collapsedCount: collapsedCount, isShowingAll: false) > 0 ? steps.first?.id : nil
    }

    /// What "Show all" does: writes it, and how many steps it reveals, then shows them all in the standard motion of
    /// `motion`, for as long as the timeline shows.
    static func showAll(
        _ isShowingAll: Binding<Bool>,
        revealing count: Int,
        motion: Theme.MotionStyle,
        events: StatusTimelineEvents
    ) {
        events.showAll(revealing: count)
        withAnimation(motion.animation(.standard)) {
            isShowingAll.wrappedValue = true
        }
    }
}
