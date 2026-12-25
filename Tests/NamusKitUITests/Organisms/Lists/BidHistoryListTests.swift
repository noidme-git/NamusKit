import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The bids placed on an auction, in the app's order: each one row, who bid in the app's words, then how much and
/// when; with none, the app's words for that.
@MainActor
struct BidHistoryListTests {
    private typealias Look = BidHistoryListLook

    /// 4 Dec 2026, in the morning.
    static let now = Date(timeIntervalSince1970: 1_796_371_200)

    static func bid(_ id: String, _ bidder: String, _ amount: Decimal, minutesAgo: Double) -> BidHistoryList.Bid {
        BidHistoryList.Bid(
            id: id,
            bidder: Text(verbatim: bidder),
            amount: Price(amount: amount, currencyCode: "INR"),
            date: now.addingTimeInterval(-minutesAgo * 60)
        )
    }

    static let bids = [
        bid("b3", "You", 12_500, minutesAgo: 2),
        bid("b2", "Bidder 2", 12_000, minutesAgo: 40),
        bid("b1", "Bidder 1", 11_000, minutesAgo: 300)
    ]

    static func list(_ bids: [BidHistoryList.Bid] = bids) -> some View {
        BidHistoryList(bids, empty: Text(verbatim: "No bids yet")).frame(width: 360)
    }

    @Test("Each bid's amount is read with its currency in words, the amounts in the app's order")
    func amountsRead() throws {
        let values = AppliedAccessibilityReading.values(in: Self.list())
        let places = try Self.bids.map { bid in
            try #require(values.firstIndex(of: PriceFormat.amountAccessibility(bid.amount)), "\(bid.id)")
        }
        #expect(places == places.sorted(), "in the order the app gives")
    }

    @Test("Each bid's time is read in full, as a timestamp reads")
    func timesRead() {
        let calendar = Calendar(identifier: .gregorian)
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        let locale = Locale(identifier: "en_IN")
        let values = AppliedAccessibilityReading.values(
            in: Self.list()
                .environment(\.calendar, calendar)
                .environment(\.timeZone, utc)
                .environment(\.locale, locale)
        )
        for bid in Self.bids {
            let moment = TimestampMoment(
                date: bid.date,
                now: Self.now,
                calendar: calendar,
                timeZone: utc,
                locale: locale
            )
            #expect(values.contains(TimestampFormat.accessibility(.relative, at: moment)), "\(bid.id)")
        }
    }

    @Test("Each bid is one row: who bid, then how much and when, read together as a list's row reads")
    func oneElementEach() {
        let combined = ViewAccessibility(element: .combined)
        #expect(ListRow<EmptyView, Text, EmptyView>.accessibility == combined)
        let values = AppliedAccessibilityReading.values(in: Self.list())
        #expect(values.count { $0 == combined } == 2 * Self.bids.count, "a row, and its amount within it, for each bid")
    }

    @Test("The rows are a group; with no bids, the list shows the app's words alone")
    func emptyAndGroup() {
        let values = AppliedAccessibilityReading.values(in: Self.list())
        #expect(values.contains(Look.accessibility))
        #expect(Look.accessibility.element == .container)
        let empty = AppliedAccessibilityReading.values(in: Self.list([]))
        #expect(!empty.contains { $0.element == .combined }, "no rows")
        #expect(!empty.contains(Look.accessibility), "no group around the app's words alone")
    }

    @Test("It writes how many bids it shows as it appears and as that changes, never an amount, a name or a date")
    func logsCount() throws {
        let log = ComponentLog()
        // Held while it's read: a view let go of disappears, and writes so.
        let drawn = DrawnAccessibility(Self.list().log(log.log))
        #expect(log.written == [Written(.debug, "shown count=3")])
        withExtendedLifetime(drawn) {}
        let events = BidHistoryListEvents(log: log.log)
        events.changed(4)
        events.disappeared()
        #expect(log.written.suffix(2) == [Written(.debug, "changed count=4"), Written(.debug, "disappeared")])
        for entry in log.sink.entries {
            #expect(!entry.message.contains("12"), "\(entry.message)")
            #expect(!entry.message.contains("You"), "\(entry.message)")
        }
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction, with bids and without",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let lists = VStack(spacing: 16) {
            Self.list()
            Self.list([])
        }
        .padding(20)
        try ComponentDirection.expectDraws(lists, width: 400, height: 420, family: family, direction: direction)
    }

    @Test(
        "Who bid starts at the leading edge and the amount after it, in either direction",
        arguments: ComponentDirection.directions
    )
    func bidderLeading(direction: LayoutDirection) throws {
        let bid = BidHistoryList.Bid(
            id: "b",
            bidder: ComponentDirection.probe(ComponentDirection.red),
            amount: Price(amount: 500, currencyCode: "INR"),
            date: Self.now
        )
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: BidHistoryList([bid], empty: Text(verbatim: "None")).frame(width: 360),
            family: .solid,
            direction: direction
        )
    }

    /// Stacked under who bid at the accessibility sizes, the amount and the time kept their trailing alignment, so the
    /// narrower of the two sat at the far edge, in line with neither the other nor who bid.
    @Test(
        "Stacked at the accessibility sizes, the amount and the time start where who bid starts, in either direction",
        arguments: ComponentDirection.directions
    )
    func stackedFromLeading(direction: LayoutDirection) throws {
        let bid = BidHistoryList.Bid(
            id: "b",
            bidder: ComponentDirection.probe(ComponentDirection.red),
            amount: Price(amount: 500, currencyCode: "INR"),
            date: Self.now
        )
        let pixels = try ComponentDirection.draw(
            BidHistoryList([bid], empty: Text(verbatim: "None"))
                .frame(width: 360)
                .environment(\.dynamicTypeSize, .accessibility3),
            in: .solid,
            direction: direction
        )
        let palette = Theme.Family.solid.theme.palette(for: .light)
        /// The column nearest the leading edge that shows `colour`, by the pixels `rows(showing:)` counts: at least
        /// half covered, since a role's colour may be drawn short of fully opaque.
        func leadingEdge(of colour: SRGBColor) throws -> Int {
            let columns = pixels.rows(showing: colour).flatMap { row in
                (0..<pixels.width).filter { pixels.shows(colour, column: $0, row: row) }
            }
            let edge = direction == .leftToRight ? columns.min() : columns.max()
            return try #require(edge, "\(colour) draws")
        }
        let bidder = try leadingEdge(of: ComponentDirection.red)
        // Two points a side for each line's first letter, against the hundred points or so the two lines differ by.
        let room = 8
        let amount = try leadingEdge(of: palette.primaryText)
        let time = try leadingEdge(of: palette.secondaryText)
        #expect(abs(amount - bidder) <= room, "the amount, under who bid: \(amount) and \(bidder)")
        #expect(abs(time - bidder) <= room, "the time, under who bid: \(time) and \(bidder)")
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            BidHistoryList(Self.bids, empty: Text(verbatim: "No bids yet")),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Who bid and the amounts, in each script and its digits, show inside a narrow phone at every size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let bids = [
            BidHistoryList.Bid(
                id: "s",
                bidder: Text(verbatim: sample.title),
                amount: Price(amount: 1_25_000, currencyCode: "INR"),
                date: Self.now
            )
        ]
        try ComponentScripts.expectNativeDigits(
            BidHistoryList(bids, empty: Text(verbatim: sample.label)),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
        try ComponentScripts.expectInside(
            BidHistoryList([], empty: Text(verbatim: sample.label)),
            textSize: textSize,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
