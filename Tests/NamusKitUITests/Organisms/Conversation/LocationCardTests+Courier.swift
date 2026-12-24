import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Someone bringing something to the person, such as a courier with an order, on its way as a location card: the app's
/// words for where they are, such as "3 stops away", then when they're expected, hours today or the days otherwise;
/// never Stop Sharing, and never where anyone is in the log.
@MainActor
struct LocationCardCourierTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = LocationCardLook

    /// Monday, 30 November 2026, 00:53:20 UTC: the injected clock.
    static let now = LocationCardTests.now
    static let order = PlaceSummary(id: "order", name: Text(verbatim: "Your order"))

    /// 2 to 3 pm on the day of `now`, UTC.
    static let afternoon = now.addingTimeInterval(47_200)...now.addingTimeInterval(50_800)
    /// Half past 2 to quarter to 3 that day: the window once the courier is near.
    static let soon = now.addingTimeInterval(49_000)...now.addingTimeInterval(49_900)
    /// 10 am to noon the next day.
    static let tomorrow = now.addingTimeInterval(119_200)...now.addingTimeInterval(126_400)

    /// The lines under the card's name for `sharing` with the app's `status`, at `now`, as English reads them; the
    /// narrow spaces dates put around a dash and before am and pm read as plain ones, and every letter in lower case,
    /// as English in India writes am and pm.
    static func lines(_ sharing: LocationCard.Sharing, status: String?, spoken: Bool = false) -> [String] {
        let moment = LocationCardMoment(
            now: now,
            calendar: LocationCardTests.calendar,
            timeZone: .gmt,
            locale: LocationCardTests.english
        )
        return Look.lines(sharing, status: status.map { Text(verbatim: $0) }, at: moment, spoken: spoken)
        .map { line in
            String(line.text.spokenWords.map { ["\u{2009}", "\u{202F}", "\u{00A0}"].contains($0) ? " " : $0 })
                .lowercased()
        }
    }

    @Test("A courier is its own phase, whether or not the app knows when it arrives; it never ends by itself")
    func phase() {
        #expect(Look.phase(.courier(arrival: Self.afternoon), at: Self.now) == .courier)
        #expect(Look.phase(.courier(arrival: nil), at: Self.now) == .courier)
        #expect(Look.phase(.courier(arrival: Self.afternoon), at: Self.afternoon.upperBound) == .courier)
    }

    @Test("On the way, it says the app's words, then the hours it's expected in today")
    func onTheWay() {
        #expect(Self.lines(.courier(arrival: Self.afternoon), status: "3 stops away") == [
            "3 stops away", "2:00 – 3:00 pm"
        ])
    }

    @Test("Nearby, the app's words change and the window narrows; another day's window names the day")
    func nearby() {
        #expect(Self.lines(.courier(arrival: Self.soon), status: "Nearby") == ["nearby", "2:30 – 2:45 pm"])
        #expect(Self.lines(.courier(arrival: Self.tomorrow), status: "Booked") == ["booked", "tomorrow"])
    }

    @Test("Arrived, with no window left, it says the app's words alone; with neither, nothing")
    func arrived() {
        #expect(Self.lines(.courier(arrival: nil), status: "Arrived") == ["arrived"])
        #expect(Self.lines(.courier(arrival: nil), status: nil).isEmpty)
        #expect(Self.lines(.courier(arrival: Self.afternoon), status: nil) == ["2:00 – 3:00 pm"])
    }

    @Test("The app's words come first on a live location too, then the kit's own lines")
    func liveWithStatus() {
        let live = LocationCard.Sharing.live(until: Self.now.addingTimeInterval(3_600), updated: Self.now)
        let lines = Self.lines(live, status: "On the bus")
        #expect(lines.first == "on the bus")
        #expect(lines.count == 3)
    }

    @Test("VoiceOver reads the courier by the app's name, then the app's words, then when they're expected")
    func reading() throws {
        let later = Date.now.addingTimeInterval(10 * 24 * 3_600)
        let card = DrawnAccessibility(
            LocationCard(
                Self.order,
                sharing: .courier(arrival: later...later.addingTimeInterval(3_600)),
                status: Text(verbatim: "3 stops away")
            ) {}
        )
        let read = try #require(card.applied.first { AccessibilityWords($0).label == "Your order" })
        let value = try #require(AccessibilityWords(read).value)
        #expect(value.hasPrefix("3 stops away, "), "the app's words, then the arrival: \(value)")
        #expect(value.count > "3 stops away, ".count)
    }

    @Test("A courier never shows Stop Sharing, even where the app could stop one's own live location")
    func noStop() throws {
        #expect(!Look.showsStop(.courier, canStop: true))
        func height(_ card: some View) throws -> Int {
            try ComponentDirection.draw(card.frame(width: 300), in: .solid, direction: .leftToRight).height
        }
        let sharing = LocationCard.Sharing.courier(arrival: nil)
        let status = Text(verbatim: "3 stops away")
        let canStop = LocationCard(Self.order, sharing: sharing, status: status, onOpen: {}, onStop: {})
        let cannot = LocationCard(Self.order, sharing: sharing, status: status, onOpen: {})
        #expect(try height(canStop) == height(cannot))
    }

    @Test("It writes its phase, courier, as it appears; never the place, the app's words, a time or where anyone is")
    func logs() {
        let log = ComponentLog()
        let card = LocationCard(
            Self.order,
            sharing: .courier(arrival: Self.afternoon),
            status: Text(verbatim: "3 stops away")
        ) {}
        _ = Stage(card.log(log.log))
        #expect(log.written == [Written(.debug, "appeared phase=courier")])
    }

    @Test(
        "It draws in each direction, in every theme, the app's words from the leading edge: on the way and arrived",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let nothing = {}
        let all = VStack(spacing: 16) {
            LocationCard(
                LocationCardTests.place,
                sharing: .courier(arrival: Self.afternoon),
                status: Text(verbatim: "3 stops away"),
                onOpen: nothing
            )
            LocationCard(
                Self.order,
                sharing: .courier(arrival: nil),
                status: Text(verbatim: "Arrived"),
                onOpen: nothing
            )
        }
        try ComponentDirection.expectDraws(all, width: 300, height: 560, family: family, direction: direction)
        // A name that wraps across the card, so its words reach both edges and the status's side shows.
        let long = PlaceSummary(id: "long", name: Text(verbatim: "Order 4471, on its way across town to the house"))
        let probe = LocationCard(
            long,
            sharing: .courier(arrival: nil),
            status: ComponentDirection.probe(ComponentDirection.red, squares: 2),
            onOpen: nothing
        )
        .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: probe,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The app's words in each script stay whole inside a narrow card, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { status in
            LocationCard(Self.order, sharing: .courier(arrival: nil), status: status) {}
        }
    }

    @Test("The gallery shows a courier on the way")
    func sample() {
        #expect(ShareSample.allCases.contains(.locationCardCourier))
    }
}
