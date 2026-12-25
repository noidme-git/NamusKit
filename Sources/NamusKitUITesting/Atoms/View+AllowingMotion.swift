import NamusKitUI
import SwiftUI

extension View {
    /// The views below with none of the settings on that hold moving content still: Reduce Motion off, and neither
    /// VoiceOver nor Switch Control running, whatever the Mac running the test has. What each place that draws a
    /// test's view states, so a view draws the same on any Mac: on a hosted runner that held motion, a carousel drew
    /// no Pause button.
    ///
    /// A test of one of the settings states it on its own view, below this, and wins:
    ///
    /// ```swift
    /// WindowedView(carousel.environment(\._accessibilityReduceMotion, true))
    /// ```
    package func allowingMotion() -> some View {
        environment(\._accessibilityReduceMotion, false)
            .environment(\.assistiveTechnologyOverride, false)
    }
}
