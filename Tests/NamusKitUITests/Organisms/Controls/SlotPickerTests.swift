import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SlotPickerTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = SlotPickerLook

    /// The calendar the windows are counted in: days start at midnight in India.
    static let calendar = TimestampFormat.zoned(Calendar(identifier: .gregorian), in: india)
    static let india = TimeZone(identifier: "Asia/Kolkata") ?? .gmt

    /// A picker of `slots` drawn in UTC, where these windows fall on the days they fall on in India: what a test of the
    /// days' spoken names draws, since the tests read a date's words in UTC, and SwiftUI writes a date in the time zone
    /// it's drawn in, as a device writes it in the person's.
    static func readInUTC(_ picker: SlotPicker) -> some View {
        picker
            .environment(\.timeZone, .gmt)
            .environment(\.calendar, Calendar(identifier: .gregorian))
            .frame(width: 360)
    }

    /// A window on 19 December from `start` to `end` o'clock, or on the day after with `nextDay`.
    static func window(
        _ id: String,
        _ start: Int,
        _ end: Int,
        nextDay: Bool = false,
        availability: TimeSlot.Availability = .available,
        fee: Price? = nil
    ) -> TimeSlot {
        let day = nextDay ? 20 : 19
        let date = { (hour: Int) in
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? .distantPast
        }
        return TimeSlot(
            id: id,
            interval: DateInterval(start: date(start), end: date(end)),
            availability: availability,
            fee: fee
        )
    }

    /// Two windows on Saturday the 19th, the first full and the second ₹30, and three on Sunday the 20th: one free,
    /// one with few left and one full.
    static let slots = [
        window("sat-am", 9, 11, availability: .full),
        window("sat-pm", 14, 16, fee: Price(amount: 30, currencyCode: "INR")),
        window("sun-am", 9, 11, nextDay: true, fee: Price(amount: 0, currencyCode: "INR")),
        window("sun-noon", 11, 13, nextDay: true, availability: .limited(Text(verbatim: "2 left"))),
        window("sun-pm", 18, 20, nextDay: true, availability: .full)
    ]

    @Test("Its days are the days its windows start on, in their order, each holding its windows' places")
    func days() {
        let days = Look.days(of: Self.slots, calendar: Self.calendar)
        #expect(days.map(\.slots) == [[0, 1], [2, 3, 4]])
        #expect(days.map(\.start) == [Self.slots[0].interval.start, Self.slots[2].interval.start].map {
            Self.calendar.startOfDay(for: $0)
        })
        #expect(Set(days.map(\.id)).count == 2, "each day's chip keeps an identifier of its own")
        #expect(Look.days(of: [], calendar: Self.calendar).isEmpty)
    }

    @Test("It shows the day a person chose; else the chosen window's; else the first a window can be booked on")
    func shownDay() {
        let days = Look.days(of: Self.slots, calendar: Self.calendar)
        #expect(Look.shownDay(stored: nil, in: days, slots: Self.slots, selection: nil) == 0)
        #expect(Look.shownDay(stored: nil, in: days, slots: Self.slots, selection: "sun-noon") == 1)
        #expect(Look.shownDay(stored: days[0].start, in: days, slots: Self.slots, selection: "sun-noon") == 0)
        let fullFirst = [Self.slots[0], Self.slots[3]]
        let fullFirstDays = Look.days(of: fullFirst, calendar: Self.calendar)
        #expect(Look.shownDay(stored: nil, in: fullFirstDays, slots: fullFirst, selection: nil) == 1)
        let allFull = [Self.slots[0]]
        #expect(Look.shownDay(stored: nil, in: Look.days(of: allFull, calendar: Self.calendar), slots: allFull,
                              selection: nil) == 0, "every window full: the first day, struck through")
        #expect(Look.shownDay(stored: nil, in: [], slots: [], selection: nil) == nil)
        let gone = Self.calendar.date(byAdding: .day, value: 9, to: days[0].start)
        #expect(Look.shownDay(stored: gone, in: days, slots: Self.slots, selection: nil) == 0, "a day no longer there")
    }

    /// A window's hours as the locale's clock writes them in English, in India: what its chip starts with.
    static func hours(of slot: TimeSlot) -> String {
        (slot.interval.start..<slot.interval.end)
            .formatted(Look.timeStyle(calendar: calendar, timeZone: india).locale(Locale(identifier: "en_IN")))
    }

    /// What `slot`'s chip shows and VoiceOver reads of it, in English.
    static func titleWords(of slot: TimeSlot) -> String {
        Look.title(of: slot, calendar: calendar, timeZone: india).spokenWords
    }

    /// Nothing tested the words a window's chip shows and VoiceOver reads: a fee on a full window, a lost "Free" or
    /// the app's few-left words dropped would have passed.
    @Test("A window's chip says its hours, then its fee, Free for none, then the app's words where few are left")
    func windowWords() {
        let rupees = Price(amount: 30, currencyCode: "INR")
        #expect(Self.titleWords(of: Self.slots[1]) == "\(Self.hours(of: Self.slots[1])), ₹30")
        #expect(Self.titleWords(of: Self.slots[2]) == "\(Self.hours(of: Self.slots[2])), Free", "a fee of zero")
        #expect(Self.titleWords(of: Self.slots[3]) == "\(Self.hours(of: Self.slots[3])), 2 left", "no fee given")
        let few = Self.window("few", 11, 13, availability: .limited(Text(verbatim: "2 left")), fee: rupees)
        #expect(Self.titleWords(of: few) == "\(Self.hours(of: few)), ₹30, 2 left", "the fee, then the app's words")
        #expect(Look.isTakingChoice(Self.slots[1]))
        #expect(Look.isTakingChoice(Self.slots[3]))
        #expect(!Look.isTakingChoice(Self.slots[0]), "a full window can't be chosen")
        #expect(String(localized: Look.fullWords) == "Full")
    }

    /// The picker struck full windows itself, beside the chip group's own look for an option that can't be had: two
    /// owners of one look, and passing the windows to the group as they were would have struck "Full" too and read
    /// "unavailable" after it.
    @Test("A full window's hours are struck by its chip group and followed by Full, read once, with no fee")
    func fullWindowWords() {
        let full = Self.window("full", 9, 11, availability: .full, fee: Price(amount: 30, currencyCode: "INR"))
        #expect(Self.titleWords(of: full) == Self.hours(of: full), "the hours alone: the group adds the rest")
        let days = Look.days(of: Self.slots, calendar: Self.calendar)
        #expect(Look.fullWindows(of: days[0], in: Self.slots) == ["sat-am"])
        #expect(Look.fullWindows(of: days[1], in: Self.slots) == ["sun-pm"])
        let option = FilterFacet.Option(
            id: full.id,
            title: Look.title(of: full, calendar: Self.calendar, timeZone: Self.india)
        )
        let chip = ChipGroupLook.title(of: option, isUnavailable: true, unavailableWords: Look.fullWords)
        #expect(chip.spokenWords == "\(Self.hours(of: full)), Full")
        let spoken = ChipGroupLook.chipAccessibility(isUnavailable: true, unavailableWords: Look.fullWords)
        #expect(AccessibilityWords(spoken).value == nil, "Full is read in the chip's words, never Unavailable after it")
        let selection = HeldValue<TimeSlot.ID?>("sun-noon")
        let applied = AppliedAccessibilityReading.values(
            in: SlotPicker(String("Delivery slot"), slots: Self.slots, selection: selection.binding)
                .environment(\.timeZone, Self.india)
                .frame(width: 360)
        )
        #expect(!applied.contains { AccessibilityWords($0).value == "Unavailable" })
    }

    /// The days could only read as dates, so an app couldn't say "Today" or "Tomorrow", as delivery pickers do.
    @Test("A day shows and is read in the app's words where it gives them, and as its date where it doesn't")
    func dayTitles() {
        let selection = HeldValue<TimeSlot.ID?>("sun-noon")
        let utc = TimestampFormat.zoned(Calendar(identifier: .gregorian), in: .gmt)
        let days = Look.days(of: Self.slots, calendar: utc)
        let picker = SlotPicker(String("Delivery slot"), slots: Self.slots, selection: selection.binding) { day in
            day == days[1].start ? Text(verbatim: "Tomorrow") : nil
        }
        let groups = AppliedAccessibilityReading.values(in: Self.readInUTC(picker)).filter { $0.element == .container }
        #expect(Set(groups.map { AccessibilityWords($0).label }) == ["Delivery slot", "Tomorrow"])
        selection.value = "sat-pm"
        let dated = AppliedAccessibilityReading.values(in: Self.readInUTC(picker)).filter { $0.element == .container }
        #expect(Set(dated.map { AccessibilityWords($0).label }) == ["Delivery slot", "Saturday, 19 December 2026"])
    }

    @Test("Choosing a day shows its windows, written at info by its place; tapping the shown day again keeps it")
    func chooseDay() {
        let log = ComponentLog()
        let days = Look.days(of: Self.slots, calendar: Self.calendar)
        let shown = HeldValue<Date?>(nil)
        Look.chooseDay(days[1].id, in: days, shown: shown.binding, events: SlotPickerEvents(log: log.log))
        #expect(shown.value == days[1].start)
        Look.chooseDay(nil, in: days, shown: shown.binding, events: SlotPickerEvents(log: log.log))
        #expect(shown.value == days[1].start, "a day stays shown")
        #expect(log.written == [Written(.info, "dayChosen index=1")])
    }

    @Test("Choosing a window sets the app's selection, written at info by its place; a full one is refused, warned")
    func chooseSlot() {
        let log = ComponentLog()
        let selection = HeldValue<TimeSlot.ID?>(nil)
        let events = SlotPickerEvents(log: log.log)
        Look.choose("sun-noon", in: Self.slots, selection: selection.binding, events: events)
        #expect(selection.value == "sun-noon")
        Look.choose("sat-am", in: Self.slots, selection: selection.binding, events: events)
        #expect(selection.value == "sun-noon", "full: the choice stays where it was")
        Look.choose(nil, in: Self.slots, selection: selection.binding, events: events)
        #expect(selection.value == nil, "tapping the chosen window clears it, as a chip group's one choice does")
        Look.choose("elsewhere", in: Self.slots, selection: selection.binding, events: events)
        #expect(selection.value == nil)
        #expect(log.written == [
            Written(.info, "slotChosen index=3"),
            Written(.warning, "fullChosen index=0")
        ])
    }

    @Test("A chosen window that has since filled up is found, so the picker warns of it as it shows")
    func chosenFull() {
        #expect(Look.fullChosen("sat-am", in: Self.slots) == 0)
        #expect(Look.fullChosen("sun-pm", in: Self.slots) == 4)
        #expect(Look.fullChosen("sun-noon", in: Self.slots) == nil)
        #expect(Look.fullChosen(nil, in: Self.slots) == nil)
        let log = ComponentLog()
        Look.warnIfFull("sun-pm", in: Self.slots, events: SlotPickerEvents(log: log.log))
        Look.warnIfFull("sun-noon", in: Self.slots, events: SlotPickerEvents(log: log.log))
        #expect(log.written == [Written(.warning, "fullChosen index=4")])
    }

    @Test("VoiceOver reads the days as a group named by the picker's title, and the windows by the day shown")
    func accessibility() {
        let selection = HeldValue<TimeSlot.ID?>("sun-noon")
        let values = AppliedAccessibilityReading.values(
            in: Self.readInUTC(SlotPicker(String("Delivery slot"), slots: Self.slots, selection: selection.binding))
        )
        let groups = values.filter { $0.element == .container }
        #expect(groups.count == 2, "the days, then the shown day's windows")
        #expect(
            Set(groups.map { AccessibilityWords($0).label }) == ["Delivery slot", "Sunday, 20 December 2026"],
            "the days by the picker's title, the windows by their day in full"
        )
    }

    @Test("The space between its days and its windows comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(SlotPickerMetrics(SlotPickerTokens(), in: theme).spacing == theme.spacing.medium)
        let custom = SlotPickerMetrics(SlotPickerTokens(spacing: 4), in: theme)
        #expect(custom.spacing == (4 * theme.density.scale).rounded())
        #expect(SlotPickerTokens(spacing: 4).overridden(by: SlotPickerTokens()) == SlotPickerTokens(spacing: 4))
        let overridden = SlotPickerTokens(spacing: 4).overridden(by: SlotPickerTokens(spacing: 2))
        #expect(overridden == SlotPickerTokens(spacing: 2))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let selection = HeldValue<TimeSlot.ID?>("sun-noon")
        try ComponentDirection.expectDraws(
            SlotPicker(String("Delivery slot"), slots: Self.slots, selection: selection.binding)
                .environment(\.timeZone, Self.india)
                .frame(width: 360)
                .padding(20),
            width: 400,
            height: 400,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        let selection = HeldValue<TimeSlot.ID?>("sun-noon")
        try ComponentScripts.expectInside(
            SlotPicker(String("Delivery slot"), slots: Self.slots, selection: selection.binding)
                .environment(\.timeZone, Self.india),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
