import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``LocationLine`` in each status, then taps it through the seam its button calls, and returns what it
    /// writes: the status it showed, never the app's words.
    static func driveLocationLine(_ log: Log) -> [Written] {
        // Drawing it writes nothing, in any status; a tap goes through the seam its button calls.
        for status in LocationLine.Status.allCases {
            _ = Stage(LocationLine(appText, status: status) {}.log(log))
        }
        LocationLine.tap(.notServiceable, events: LocationLineEvents(log: log)) {}
        return [Written(.info, "tapped status=notServiceable")]
    }
}
