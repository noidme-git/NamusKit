import NamusKitUI
import SwiftUI

/// Where a test keeps the taps the buttons in a drawn view's rows handed up, the last time it was drawn: what each
/// button calls as it runs, before its own action.
@MainActor
package final class KeptRowTaps {
    /// The buttons' taps, in the order they're drawn.
    package private(set) var handles: [TemplateRowTaps.Handle] = []

    /// A keeper that holds no taps yet.
    package init() {}

    /// Keeps `handles`, and returns nothing to draw.
    package func keep(_ handles: [TemplateRowTaps.Handle]) -> Color {
        self.handles = handles
        return .clear
    }
}
