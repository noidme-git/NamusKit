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

    /// Draws a ``DisclosureRow`` closed and open, and the system's group in ``DisclosureRowStyle``, then opens and
    /// closes it through the seam its button calls, and returns what it writes: whether it opened, never its words.
    static func driveDisclosureRow(_ log: Log) -> [Written] {
        // Drawing it writes nothing, open or closed; a tap goes through the seam its button calls.
        for isExpanded in [false, true] {
            _ = Stage(DisclosureRow(appText, isExpanded: .constant(isExpanded)) { Text(appText) }.log(log))
        }
        _ = Stage(
            DisclosureGroup(appText) { Text(appText) }
                .disclosureGroupStyle(DisclosureRowStyle())
                .log(log)
        )
        let isExpanded = HeldValue(false)
        let events = DisclosureRowEvents(log: log)
        _ = DisclosureRowLook.toggle(isExpanded.binding, motion: .standard, events: events)
        _ = DisclosureRowLook.toggle(isExpanded.binding, motion: .standard, events: events)
        return [
            Written(.info, "toggled isExpanded=true"),
            Written(.info, "toggled isExpanded=false")
        ]
    }
}
