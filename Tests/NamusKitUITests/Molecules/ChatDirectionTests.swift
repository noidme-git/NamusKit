import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The directional conversation molecules, right to left as well as left to right, in every built-in theme: what leads
/// is drawn at the leading edge, the left, or the right right to left.
@MainActor
struct ChatDirectionTests {
    /// A fixed moment, so the time draws the same each time.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    @Test(
        "A time line's delivery mark comes last, at the trailing edge, after the flags and the time",
        arguments: Theme.Family.allCases
    )
    func deliveryMarkTrails(family: Theme.Family) throws {
        // Read, so the mark alone is in the accent; the flags and the time are in quieter colours.
        let line = TimestampLine(Self.moment, status: .read, flags: [.edited, .starred])
        let accent = family.theme.palette(for: .light).accent.text
        for direction in ComponentDirection.directions {
            try ComponentDirection.expect(accent, isLeading: false, in: line, family: family, direction: direction)
        }
    }
}
