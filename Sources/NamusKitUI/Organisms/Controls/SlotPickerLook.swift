import NamusKitCore
import SwiftUI

/// How a slot picker groups its windows into days, which day it shows, what a choice does, and its words.
///
/// Pure value code but ``chooseDay(_:in:shown:events:)``, ``choose(_:in:selection:events:)`` and
/// ``warnIfFull(_:in:events:)``, which write to the log.
enum SlotPickerLook {
    /// A day windows start on.
    struct Day: Equatable, Identifiable {
        /// When the day starts, in the calendar the windows were counted in.
        let start: Date
        /// The places of its windows among the picker's, in the app's order.
        let slots: [Int]

        /// Its chip's identifier: when it starts, which no other day shares.
        var id: String {
            String(start.timeIntervalSinceReferenceDate)
        }
    }

    /// How full a window is, as its chip says it.
    enum Note: Equatable {
        /// Open, with nothing to say.
        case available
        /// Open, with the app's words on how little is left.
        case limited
        /// Fully booked: struck through, "Full", and not to be chosen.
        case full
    }

    /// The days `slots` start on, counted in `calendar`, earliest first, each with its windows' places in the app's
    /// order.
    static func days(of slots: [TimeSlot], calendar: Calendar) -> [Day] {
        var days: [Date: [Int]] = [:]
        for (index, slot) in slots.enumerated() {
            days[calendar.startOfDay(for: slot.interval.start), default: []].append(index)
        }
        return days.keys.sorted().map { Day(start: $0, slots: days[$0] ?? []) }
    }

    /// The place among `days` of the day to show: the one a person chose, while it's still there; else the day of the
    /// chosen window; else the first with a window that can be booked; else the first. Nil for no days.
    static func shownDay(stored: Date?, in days: [Day], slots: [TimeSlot], selection: TimeSlot.ID?) -> Int? {
        guard !days.isEmpty else { return nil }
        if let stored, let index = days.firstIndex(where: { $0.start == stored }) {
            return index
        }
        if let selection, let chosen = slots.firstIndex(where: { $0.id == selection }),
           let index = days.firstIndex(where: { $0.slots.contains(chosen) }) {
            return index
        }
        return days.firstIndex { day in day.slots.contains { slots[$0].isBookable } } ?? 0
    }

    /// How full `slot` is.
    static func note(of slot: TimeSlot) -> Note {
        switch slot.availability {
        case .available: .available
        case .limited: .limited
        case .full: .full
        }
    }

    /// Whether a person can choose `slot`: when it isn't full. A full one already chosen can still be cleared.
    static func isTakingChoice(_ slot: TimeSlot) -> Bool {
        slot.isBookable
    }

    /// Shows the day whose chip is `id`, from `days`: written to `events` by its place first. Nil, a tap on the day
    /// already shown, keeps it, since a day is always shown.
    static func chooseDay(_ id: String?, in days: [Day], shown: Binding<Date?>, events: SlotPickerEvents) {
        guard let id, let index = days.firstIndex(where: { $0.id == id }) else { return }
        events.dayChosen(index: index)
        shown.wrappedValue = days[index].start
    }

    /// Chooses the window `id` of `slots` in `selection`, written to `events` by its place first, or clears the
    /// choice for nil. A full window is refused and warned of; an `id` the picker lacks changes nothing.
    static func choose(
        _ id: TimeSlot.ID?,
        in slots: [TimeSlot],
        selection: Binding<TimeSlot.ID?>,
        events: SlotPickerEvents
    ) {
        guard let id else {
            selection.wrappedValue = nil
            return
        }
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
        guard isTakingChoice(slots[index]) else {
            events.fullChosen(index: index)
            return
        }
        events.slotChosen(index: index)
        selection.wrappedValue = id
    }

    /// The place among `slots` of the chosen window where it's full, as one chosen before it filled up is; nil
    /// otherwise.
    static func fullChosen(_ selection: TimeSlot.ID?, in slots: [TimeSlot]) -> Int? {
        guard let selection, let index = slots.firstIndex(where: { $0.id == selection }) else { return nil }
        return isTakingChoice(slots[index]) ? nil : index
    }

    /// Warns `events` where the chosen window is full, by its place.
    static func warnIfFull(_ selection: TimeSlot.ID?, in slots: [TimeSlot], events: SlotPickerEvents) {
        if let index = fullChosen(selection, in: slots) {
            events.fullChosen(index: index)
        }
    }

    /// A day's chip: "Sat, 20 Dec", in `calendar` and `timeZone`.
    static func dayStyle(calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: timeZone).weekday(.abbreviated).day().month(.abbreviated)
    }

    /// A window's hours: "9:00 – 11:00 AM", on the locale's clock, in `calendar` and `timeZone`.
    static func timeStyle(calendar: Calendar, timeZone: TimeZone) -> Date.IntervalFormatStyle {
        Date.IntervalFormatStyle(calendar: calendar, timeZone: timeZone).hour().minute()
    }

    /// What `slot`'s chip says, the same shown and read: its hours, then its fee, "Free" for none, then the app's
    /// words where few are left. A full window's hours are struck through and followed by "Full", without a fee.
    static func title(of slot: TimeSlot, calendar: Calendar, timeZone: TimeZone) -> Text {
        let hours = Text(
            slot.interval.start..<slot.interval.end,
            format: timeStyle(calendar: calendar, timeZone: timeZone)
        )
        let parts: [Text] = switch slot.availability {
        case .available: [hours] + fee(of: slot)
        case .limited(let words): [hours] + fee(of: slot) + [words]
        case .full: [hours.strikethrough(), Text(fullWords)]
        }
        return SpokenList.joined(parts) ?? hours
    }

    /// `slot`'s fee as its chip shows it, "Free" for zero; none when the app gives none.
    private static func fee(of slot: TimeSlot) -> [Text] {
        slot.fee.map { [PriceFormat.shownValue($0, zero: .free)] } ?? []
    }

    /// "Full": after the struck-through hours of a window that's fully booked.
    static var fullWords: LocalizedStringResource {
        LocalizedStringResource(
            "Full",
            bundle: #bundle,
            comment: """
                After the hours of a delivery, pickup or appointment window, which are struck through: no more \
                bookings fit in it.
                """
        )
    }
}

/// What a slot picker writes to the log, under "ui.slot-picker": the day a person shows and the window they choose,
/// each by its place, and a full window chosen. Never a window's identifier, time or fee.
struct SlotPickerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.slot-picker"

    /// Events written to `log`, under the picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person showed the day at `index` among the picker's.
    func dayChosen(index: Int) {
        log.info("dayChosen index=\(index)")
    }

    /// A person chose the window at `index` among the picker's.
    func slotChosen(index: Int) {
        log.info("slotChosen index=\(index)")
    }

    /// The window at `index`, full, was chosen: refused as a person chose it, or found chosen as it filled up.
    func fullChosen(index: Int) {
        log.warning("fullChosen index=\(index)")
    }
}

/// A slot picker's lengths where it's drawn: its tokens over the theme's.
struct SlotPickerMetrics: Hashable {
    /// The space between the days and the shown day's windows.
    let spacing: CGFloat

    /// The metrics of a picker with `tokens` in `theme`.
    init(_ tokens: SlotPickerTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
    }
}
