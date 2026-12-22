import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A delivery promise in a line or two, at a moment the tests choose: what VoiceOver reads, the cut-off kept only in
/// the full style and only before it passes, the app's words where it can't deliver, what it writes, when it updates,
/// and its words either way round, at large sizes and in other scripts.
@MainActor
struct DeliveryPromiseLineTests {
    /// Monday, 30 November 2026, 00:53 UTC.
    static let now = Date(timeIntervalSince1970: 1_796_000_000)
    static let calendar = Calendar(identifier: .gregorian)
    static let utc = TimeZone(identifier: "UTC") ?? .gmt
    static let english = Locale(identifier: "en_IN")
    static let day: TimeInterval = 24 * 60 * 60
    /// Three hours and twenty minutes from now.
    static let cutoff = now.addingTimeInterval(200 * 60)
    static let cutoffTitle = Text(verbatim: "Order in the next")
    static let fee = Price(amount: 60, currencyCode: "INR")

    /// A day `days` from now, as an arrival on that day.
    static func arrival(inDays days: Double) -> ClosedRange<Date> {
        let date = now.addingTimeInterval(days * day)
        return date...date
    }

    static let standard = DeliveryEstimate(
        isDeliverable: true,
        title: Text(verbatim: "Standard delivery"),
        arrival: arrival(inDays: 2),
        cutoff: cutoff
    )
    static let faster = DeliveryEstimate(
        isDeliverable: true,
        title: Text(verbatim: "Express delivery"),
        arrival: arrival(inDays: 1),
        fee: fee
    )
    static let unavailable = DeliveryEstimate(
        isDeliverable: false,
        title: Text(verbatim: "Not delivered to 744101"),
        notes: [Text(verbatim: "Try another address")]
    )

    /// What VoiceOver reads of a line of `estimate` and `alternative` in `style` at `moment`.
    static func reading(
        _ estimate: DeliveryEstimate = Self.standard,
        alternative: DeliveryEstimate? = Self.faster,
        style: DeliveryPromiseLine.Style = .full,
        cutoffTitle: Text? = Self.cutoffTitle,
        at moment: Date = Self.now
    ) -> ViewAccessibility {
        DeliveryPromiseLineLook.accessibility(
            [estimate] + [alternative].compactMap(\.self),
            style: style,
            cutoffTitle: cutoffTitle,
            at: DeliveryPromiseLineLook.Moment(now: moment, calendar: calendar, timeZone: utc, locale: english)
        )
    }

    /// The arrival as VoiceOver reads it at ``now``: as an arrival text reads it.
    static func spokenArrival(_ arrival: ClosedRange<Date>) -> String {
        let style = ArrivalText.style(namesDays: true, now: now, calendar: calendar, timeZone: utc)
        return ViewAccessibility.Words.formatted(arrival, format: style.spoken).english ?? ""
    }

    /// The fee as VoiceOver reads a price.
    static var spokenFee: String {
        PriceFormat.amountAccessibility(fee).englishLabel ?? ""
    }

    /// A line drawn at `moment`, as the line draws itself at each moment its schedule gives.
    static func face(
        _ estimate: DeliveryEstimate = Self.standard,
        alternative: DeliveryEstimate? = Self.faster,
        style: DeliveryPromiseLine.Style = .full,
        cutoffTitle: Text? = Self.cutoffTitle,
        at moment: Date = Self.now
    ) -> some View {
        DeliveryPromiseFace(
            estimate: estimate,
            alternative: alternative,
            style: style,
            cutoffTitle: cutoffTitle,
            now: moment
        )
        .environment(\.calendar, calendar)
        .environment(\.timeZone, utc)
    }

    /// `view` drawn in `family`, light, left to right, 280 points wide.
    static func drawn(_ view: some View, family: Theme.Family = .solid) throws -> Pixels {
        try ComponentDirection.draw(view.frame(width: 280), in: family, direction: .leftToRight)
    }

    @Test("VoiceOver reads one element: each option's words, arrival, fee, then its cut-off, in the order drawn")
    func readsInOrder() {
        let reading = Self.reading()
        let expected = [
            "Standard delivery", Self.spokenArrival(Self.arrival(inDays: 2)),
            "Order in the next", "3 hours, 20 minutes",
            "Express delivery", Self.spokenArrival(Self.arrival(inDays: 1)), Self.spokenFee
        ]
        #expect(reading.spokenGivenLabel == expected.joined(separator: ", "))
        #expect(reading.element == .ignoringParts)
        // The time left reads on focus and never ticks aloud.
        #expect(!reading.traits.contains(.updatesFrequently))
        #expect(reading.value == nil)
    }

    /// The cut-off counted down to the second, on the clock, in a line people read once and VoiceOver reads each
    /// minute, which heard the minutes rounded down.
    @Test("The cut-off counts down in hours and minutes, as a countdown in minutes does, its minutes rounded up")
    func cutoffInMinutes() {
        let moment = Self.now.addingTimeInterval(30)
        let spoken = Self.reading(at: moment).spokenGivenLabel ?? ""
        #expect(spoken.contains("Order in the next, 3 hours, 20 minutes"), "\(spoken)")
        let countdown = CountdownSpeech.accessibility(
            .minutes,
            now: moment,
            end: Self.cutoff,
            endedText: Text(verbatim: ""),
            calendar: TimestampFormat.zoned(Self.calendar, in: Self.utc)
        )
        #expect(AppliedAccessibilityReading.values(in: Self.face(at: moment)).contains(countdown))
    }

    @Test("The compact style leaves the cut-off out, so a grid of cards stays still")
    func compactLeavesOutTheCutoff() {
        let expected = [
            "Standard delivery", Self.spokenArrival(Self.arrival(inDays: 2)),
            "Express delivery", Self.spokenArrival(Self.arrival(inDays: 1)), Self.spokenFee
        ]
        #expect(Self.reading(style: .compact).spokenGivenLabel == expected.joined(separator: ", "))
        #expect(DeliveryPromiseLineLook.cutoffs(of: [Self.standard, Self.faster], style: .compact, hasTitle: true)
            .isEmpty)
    }

    @Test("Once the cut-off passes, or without the app's words for it, its line goes")
    func cutoffGoes() {
        let withoutCutoff = Self.reading(style: .compact).spokenGivenLabel
        #expect(Self.reading(at: Self.cutoff).spokenGivenLabel == withoutCutoff)
        #expect(Self.reading(at: Self.cutoff.addingTimeInterval(60)).spokenGivenLabel == withoutCutoff)
        #expect(Self.reading(cutoffTitle: nil).spokenGivenLabel == withoutCutoff)
        #expect(Self.reading(at: Self.cutoff.addingTimeInterval(-59)).spokenGivenLabel != withoutCutoff)
    }

    @Test("Past the cut-off, the full line draws as the compact one; before it, the cut-off's line is drawn")
    func cutoffDrawn() throws {
        let compact = try Self.drawn(Self.face(style: .compact))
        let passed = try Self.drawn(Self.face(at: Self.cutoff))
        let before = try Self.drawn(Self.face())
        #expect(passed.height == compact.height)
        #expect(before.height > compact.height)
    }

    @Test("Where it can't deliver, the app's words and notes are read, and drawn in the warning's colour")
    func notDeliverable() throws {
        let reading = Self.reading(Self.unavailable, alternative: nil)
        #expect(reading.spokenGivenLabel == "Not delivered to 744101, Try another address")
        let warning = Theme.Family.solid.theme.palette(for: .light).warning.text
        let drawn = try Self.drawn(Self.face(Self.unavailable, alternative: nil))
        #expect(!drawn.rows(showing: warning).isEmpty)
        let deliverable = try Self.drawn(Self.face(alternative: nil))
        #expect(deliverable.rows(showing: warning).isEmpty)
        // Its cut-off and arrival say nothing once it can't deliver.
        var cannot = Self.standard
        cannot.isDeliverable = false
        #expect(Self.reading(cannot, alternative: nil).spokenGivenLabel == "Standard delivery")
    }

    @Test("A deliverable option's notes are neither drawn nor read: the line shows notes only where it can't deliver")
    func deliverableNotesLeftOut() throws {
        var noted = Self.standard
        noted.notes = [Text(verbatim: "Leave it with a neighbour")]
        #expect(Self.reading(noted, alternative: nil) == Self.reading(alternative: nil))
        let drawnNoted = try Self.drawn(Self.face(noted, alternative: nil))
        let drawnPlain = try Self.drawn(Self.face(alternative: nil))
        #expect(drawnNoted.height == drawnPlain.height)
    }

    /// What `view` writes under the line's own category as it's drawn: its countdown writes its own.
    static func written(drawing view: some View) -> [LogCoverageTests.Written] {
        let log = ComponentLog()
        _ = Stage(view.log(log.log))
        return log.sink.entries
            .filter { $0.category == DeliveryPromiseLineEvents.category }
            .map { LogCoverageTests.Written($0) }
    }

    @Test("Showing writes how many options and whether a cut-off shows, at debug; never a date, a fee or a word")
    func logs() {
        #expect(Self.written(drawing: Self.face())
            == [LogCoverageTests.Written(.debug, "shown options=2 hasCutoff=true")])
        #expect(Self.written(drawing: Self.face(alternative: nil, style: .compact))
            == [LogCoverageTests.Written(.debug, "shown options=1 hasCutoff=false")])
    }

    @Test("It updates each minute before a cut-off, at the cut-off, and as each day starts; compact, only at midnight")
    func schedule() throws {
        let zoned = TimestampFormat.zoned(Self.calendar, in: Self.utc)
        let midnight = try #require(zoned.dateInterval(of: .day, for: Self.now)?.end)
        let full = DeliveryPromiseSchedule(cutoffs: [Self.cutoff], calendar: Self.calendar, timeZone: Self.utc)
        // Whole minutes counted back from the cut-off, so the time read changes as the countdown's does.
        let next = try #require(full.update(after: Self.now))
        #expect(next > Self.now && next <= Self.now.addingTimeInterval(60))
        #expect(Self.cutoff.timeIntervalSince(next).truncatingRemainder(dividingBy: 60) == 0)
        #expect(full.update(after: Self.cutoff.addingTimeInterval(-30)) == Self.cutoff)
        #expect(full.update(after: Self.cutoff) == midnight)
        let compact = DeliveryPromiseSchedule(cutoffs: [], calendar: Self.calendar, timeZone: Self.utc)
        #expect(compact.update(after: Self.now) == midnight)
        #expect(Array(compact.entries(from: Self.now, mode: .normal).prefix(2)) == [Self.now, midnight])
    }

    @Test(
        "The words start at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func order(family: Theme.Family, direction: LayoutDirection) throws {
        var probed = Self.standard
        probed.title = ComponentDirection.probe(ComponentDirection.red)
        let line = Self.face(probed, alternative: nil).frame(width: 280)
        try ComponentDirection.expect(ComponentDirection.red, isLeading: true, in: line, family: family,
                                      direction: direction)
    }

    @Test("Its parts wrap onto more lines where the width runs out")
    func wraps() throws {
        let wide = try ComponentDirection.draw(Self.face().frame(width: 420), in: .solid, direction: .leftToRight)
        let narrow = try ComponentDirection.draw(Self.face().frame(width: 140), in: .solid, direction: .leftToRight)
        #expect(narrow.height > wide.height)
    }

    @Test(
        "Its words in Hindi, Tamil and Telugu show whole, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            var estimate = Self.standard
            estimate.title = title
            return Self.face(estimate, alternative: Self.unavailable)
        }
    }
}
