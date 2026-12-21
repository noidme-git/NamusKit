import NamusKitCore
import SwiftUI

/// A choice of a window of time, such as a delivery slot, a pickup time or an appointment: a day, then a window on it.
///
/// The app gives the windows, each a ``TimeSlot`` with its hours, how full it is in the app's own words and its fee;
/// the picker groups them by the day they start on, in the person's calendar and time zone, earliest first. The days
/// show as chips on one line that scrolls sideways, under the app's title, each as its date, "Sun, 20 Dec", or in the
/// app's words where `dayTitle` gives them, such as "Tomorrow"; and the windows of the day shown as chips that wrap,
/// each saying its hours, its fee ("Free" for none) and, where the app says few are left, its words. A full window's
/// hours are struck through and followed by "Full", and it can't be chosen, so fullness never shows by colour alone.
/// It shows the day of the chosen window first, else the first day a window can be booked on, and scrolls that day's
/// chip into view as it appears and as the day shown changes.
///
/// ```swift
/// SlotPicker("Delivery slot", slots: store.slots, selection: $slot) { day in
///     calendar.isDateInTomorrow(day) ? Text("Tomorrow") : nil
/// }
/// ```
///
/// - States: available; limited, in the app's words; full; chosen.
/// - Interactions: a tap on a day shows its windows; a tap on a window chooses it, and a tap on the chosen one clears
///   it, as a chip group's one choice does.
///
/// VoiceOver reads the days as a group named by the title, each a toggle, selected while it's shown; then the windows
/// as a group named by the day, in full or in the app's words, each a toggle reading what its chip says, selected
/// while it's chosen and dimmed where it's full: "Sunday, 20 December 2026", then "11:00 AM – 1:00 PM, 2 left", or
/// "9:00 – 11:00 AM, Full". The chips start at the leading edge, so they mirror in right-to-left languages, and wrap
/// at the largest text sizes. The space between the days and the windows comes from ``SlotPickerTokens``; the chips'
/// look from ``ChipTokens``.
///
/// It writes to the log under "ui.slot-picker": at info the day a person shows and the window they choose, each by its
/// place; at warning a full window chosen, as a person tries to or as the app's chosen window fills up. Never a
/// window's identifier, hours or fee. Its chip groups write their own taps.
///
/// Don't use it to pick any date and time: that's a date picker. It never makes up scarcity: a window is limited or
/// full only as the app says.
///
/// - Made of: two ``ChipGroup``s, the days on one line and the windows wrapping, a full window struck through as a chip
///   group strikes an option that can't be had, with each fee as ``PriceText`` writes one and the words joined as
///   ``SpokenList`` joins them.
/// - Used by: an app's checkout, returns and pickups, and booking screens.
public struct SlotPicker: View {
    private let title: Text
    private let slots: [TimeSlot]
    private let selection: Binding<TimeSlot.ID?>
    private let dayTitle: (Date) -> Text?

    /// Creates a slot picker titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Delivery slot".
    ///   - slots: The windows, in any order of days; each day's in the order to show them.
    ///   - selection: The identifier of the chosen window; nil for none.
    ///   - dayTitle: The app's words for a day, given the moment it starts in the person's calendar and time zone, such
    ///     as "Today" or "Tomorrow": its chip shows them, and VoiceOver names its windows by them. Nil for its date,
    ///     which every day shows by default.
    public init(
        _ titleKey: LocalizedStringKey,
        slots: [TimeSlot],
        selection: Binding<TimeSlot.ID?>,
        dayTitle: @escaping (Date) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleKey), slots: slots, selection: selection, dayTitle: dayTitle)
    }

    /// Creates a slot picker titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        slots: [TimeSlot],
        selection: Binding<TimeSlot.ID?>,
        dayTitle: @escaping (Date) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleResource), slots: slots, selection: selection, dayTitle: dayTitle)
    }

    /// Creates a slot picker titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        slots: [TimeSlot],
        selection: Binding<TimeSlot.ID?>,
        dayTitle: @escaping (Date) -> Text? = { _ in nil }
    ) {
        self.init(Text(title), slots: slots, selection: selection, dayTitle: dayTitle)
    }

    /// Creates a slot picker titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        slots: [TimeSlot],
        selection: Binding<TimeSlot.ID?>,
        dayTitle: @escaping (Date) -> Text? = { _ in nil }
    ) {
        self.title = title
        self.slots = slots
        self.selection = selection
        self.dayTitle = dayTitle
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @EnvironmentLog private var log
    @State private var shownDay: Date?

    /// The picker.
    public var body: some View {
        let metrics = SlotPickerMetrics(theme.components.slotPicker, in: theme)
        let zoned = TimestampFormat.zoned(calendar, in: timeZone)
        let days = SlotPickerLook.days(of: slots, calendar: zoned)
        let shown = SlotPickerLook.shownDay(stored: shownDay, in: days, slots: slots, selection: selection.wrappedValue)
        let events = SlotPickerEvents(log: log)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            ChipGroup(
                title: title,
                options: days.map { day in
                    FilterFacet.Option(
                        id: day.id,
                        title: dayTitle(day.start)
                            ?? Text(day.start, format: SlotPickerLook.dayStyle(calendar: zoned, timeZone: timeZone))
                    )
                },
                selection: .single(dayChoice(in: days, shown: shown, events: events)),
                layout: .scrolling,
                accessory: EmptyView()
            )
            if let shown {
                windows(of: days[shown], calendar: zoned, events: events)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            SlotPickerLook.warnIfFull(selection.wrappedValue, in: slots, events: events)
        }
        .onChange(of: SlotPickerLook.fullChosen(selection.wrappedValue, in: slots)) {
            SlotPickerLook.warnIfFull(selection.wrappedValue, in: slots, events: events)
        }
    }

    /// The windows of `day`, as chips that wrap, the full ones struck through and followed by "Full", in a group
    /// VoiceOver names by the day in full or in the app's words.
    private func windows(of day: SlotPickerLook.Day, calendar: Calendar, events: SlotPickerEvents) -> some View {
        ChipGroup(
            title: dayTitle(day.start)
                ?? Text(day.start, format: TimestampFormat.spokenDayStyle(calendar: calendar, timeZone: timeZone)),
            options: day.slots.map { index in
                FilterFacet.Option(
                    id: slots[index].id,
                    title: SlotPickerLook.title(of: slots[index], calendar: calendar, timeZone: timeZone),
                    isEnabled: SlotPickerLook.isTakingChoice(slots[index])
                )
            },
            selection: .single(Binding {
                selection.wrappedValue
            } set: { id in
                SlotPickerLook.choose(id, in: slots, selection: selection, events: events)
            }),
            layout: .wrapping,
            accessory: EmptyView(),
            showsTitle: false,
            unavailable: SlotPickerLook.fullWindows(of: day, in: slots),
            unavailableWords: SlotPickerLook.fullWords
        )
    }

    /// The day shown, as the days' chip group reads and sets it: the chip of the day at `shown` is on, and a tap on
    /// another shows that one.
    private func dayChoice(in days: [SlotPickerLook.Day], shown: Int?, events: SlotPickerEvents) -> Binding<String?> {
        Binding {
            shown.map { days[$0].id }
        } set: { id in
            SlotPickerLook.chooseDay(id, in: days, shown: $shownDay, events: events)
        }
    }
}

#Preview {
    @Previewable @State var slot: TimeSlot.ID? = "tomorrow-noon"
    let start = Calendar.current.startOfDay(for: .now)
    let window = { (id: String, day: Int, hour: Int, availability: TimeSlot.Availability, fee: Decimal?) in
        let from = start.addingTimeInterval(TimeInterval((day * 24 + hour) * 3_600))
        return TimeSlot(
            id: id,
            interval: DateInterval(start: from, duration: 2 * 3_600),
            availability: availability,
            fee: fee.map { Price(amount: $0, currencyCode: "INR") }
        )
    }
    ThemesPreview {
        SlotPicker(
            String("Delivery slot"),
            slots: [
                window("today-pm", 0, 18, .full, 30),
                window("tomorrow-am", 1, 9, .available, 0),
                window("tomorrow-noon", 1, 11, .limited(Text(verbatim: "2 left")), 30),
                window("tomorrow-pm", 1, 18, .full, 30),
                window("later-am", 2, 9, .available, nil)
            ],
            selection: $slot
        )
        .frame(width: 320)
    }
}
