#if os(macOS)
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where a slot picker's days show: drawn once they've settled in a window, since a scroll view drawn alone shows its
/// start.
extension SlotPickerTests {
    /// A window from 9 to 11 in India on each of seven days from Saturday the 19th.
    static let week = (0..<7).map { offset in
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19 + offset, hour: 9))
        return TimeSlot(id: "day-\(offset)", interval: DateInterval(start: start ?? .distantPast, duration: 7_200))
    }

    /// The app's words for `day` in `days`: a red probe for the first, a blue one for the last, the date otherwise.
    static func probeTitle(of day: Date, in days: [SlotPickerLook.Day]) -> Text? {
        if day == days.first?.start {
            return ComponentDirection.probe(ComponentDirection.red)
        }
        if day == days.last?.start {
            return ComponentDirection.probe(ComponentDirection.blue)
        }
        return nil
    }

    /// The days started at the leading edge, so a chosen window on a later day, or any day past the first one or two
    /// at accessibility sizes, showed hours under no day on screen.
    @Test("The chosen window's day is scrolled into view past the days that don't fit, its chip in the app's words")
    func showsTheChosenDay() throws {
        let days = SlotPickerLook.days(of: Self.week, calendar: Self.calendar)
        let picker = SlotPicker(String("Delivery slot"), slots: Self.week, selection: .constant("day-6")) { day in
            Self.probeTitle(of: day, in: days)
        }
        let pixels = try ComponentDirection.drawSettled(
            picker.environment(\.timeZone, Self.india).frame(width: 240),
            in: .solid,
            direction: .leftToRight
        )
        #expect(pixels.centreColumn(of: ComponentDirection.blue) != nil, "the chosen window's day shows")
        #expect(pixels.centreColumn(of: ComponentDirection.red) == nil, "the days have scrolled past the first")
    }
}
#endif
