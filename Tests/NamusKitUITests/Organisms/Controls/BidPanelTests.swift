import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where an auction stands and a bid to place: the highest bid, how many, how the person stands, the reserve and the
/// time left, then the app's suggested bids, the most the person will pay, and the place button that asks first.
@MainActor
struct BidPanelTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = BidPanelLook

    struct Failure: Error {}

    static let now = Date(timeIntervalSinceReferenceDate: 820_000_000)

    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    static func state(
        bid: Decimal? = 12_000,
        count: Int = 14,
        ends: TimeInterval = 3 * 3_600,
        isClosed: Bool = false,
        reserve: AuctionState.Reserve? = .notMet,
        standing: AuctionState.Standing? = .outbid,
        minimum: Decimal? = 12_500
    ) -> AuctionState {
        AuctionState(
            currentBid: bid.map(rupees),
            bidCount: count,
            endDate: now.addingTimeInterval(ends),
            isClosed: isClosed,
            reserve: reserve,
            standing: standing,
            minimumNextBid: minimum.map(rupees)
        )
    }

    static let suggestions = [rupees(12_500), rupees(13_000), rupees(14_000)]

    static let words = BidPanel.Words(
        currentBid: Text(verbatim: "Current bid"),
        bids: { count in Text(verbatim: count == 1 ? "bid" : "bids") },
        standing: { standing in
            switch standing {
            case .leading: LocalizedStringResource(stringLiteral: "You're the highest bidder")
            case .outbid: LocalizedStringResource(stringLiteral: "You've been outbid")
            case .won: LocalizedStringResource(stringLiteral: "You won")
            case .lost: LocalizedStringResource(stringLiteral: "Someone else won")
            }
        },
        reserve: { reserve in
            reserve == .met
                ? LocalizedStringResource(stringLiteral: "Reserve met")
                : LocalizedStringResource(stringLiteral: "Reserve not met")
        },
        maximumBid: Text(verbatim: "Your maximum bid"),
        placeBid: Text(verbatim: "Place bid")
    )

    static func face(
        _ state: AuctionState = state(),
        at moment: Date = now,
        bid: Price? = nil,
        refusal: ValidationMessage? = nil
    ) -> some View {
        BidPanelFace(
            state: state,
            now: moment,
            bid: .constant(bid),
            suggestedBids: suggestions,
            refusal: refusal,
            words: words,
            placeBid: { _ in }
        )
        .frame(width: 390)
    }

    @Test("A bid can be placed while the auction is open, once it's at least the app's least next bid, in its money")
    func canPlace() {
        let open = Self.state()
        func can(_ bid: Price?, _ state: AuctionState = open, at time: Date = Self.now, placing: Bool = false) -> Bool {
            Look.canPlace(bid, state: state, at: time, isPlacing: placing)
        }
        #expect(can(Self.rupees(12_500)))
        #expect(can(Self.rupees(20_000)))
        #expect(!can(nil), "no bid yet")
        #expect(!can(Self.rupees(12_499)), "under the least next bid")
        #expect(!can(Price(amount: 20_000, currencyCode: "USD")), "another money")
        #expect(!can(Self.rupees(0)), "nothing")
        #expect(!can(Self.rupees(13_000), placing: true), "while one is placed")
        #expect(!can(Self.rupees(13_000), at: Self.now.addingTimeInterval(4 * 3_600)), "after its end")
        #expect(!can(Self.rupees(13_000), Self.state(isClosed: true)), "closed by the app's server")
        #expect(can(Self.rupees(1), Self.state(minimum: nil)), "any bid where the app gives no least one")
    }

    @Test("The money a bid is typed in is the bid's, else the least next bid's, the highest bid's, or a suggestion's")
    func currency() {
        let dollar = Price(amount: 1, currencyCode: "USD")
        let unbid = Self.state(bid: nil, minimum: nil)
        #expect(Look.currencyCode(bid: dollar, state: Self.state(), suggestions: []) == "USD")
        #expect(Look.currencyCode(bid: nil, state: Self.state(), suggestions: []) == "INR")
        #expect(Look.currencyCode(bid: nil, state: unbid, suggestions: Self.suggestions) == "INR")
        #expect(Look.currencyCode(bid: nil, state: unbid, suggestions: []) == nil)
    }

    @Test("Choosing a suggested bid makes it the bid, and writes its place; choosing it again clears it")
    func suggestedBid() {
        let log = ComponentLog()
        let bid = HeldValue<Price?>(nil)
        let chosen = Look.suggestionSelection(Self.suggestions, bid: bid.binding, events: BidPanelEvents(log: log.log))
        #expect(chosen.wrappedValue == nil)
        chosen.wrappedValue = Look.suggestionID(1)
        #expect(bid.value == Self.rupees(13_000))
        #expect(chosen.wrappedValue == Look.suggestionID(1))
        chosen.wrappedValue = nil
        #expect(bid.value == nil)
        bid.value = Self.rupees(13_250)
        #expect(chosen.wrappedValue == nil, "a typed bid that isn't one of them chooses none")
        #expect(log.written == [Written(.info, "suggestedBidChosen index=1")])
    }

    @Test("How the person stands has a tone, and never only a colour: the app's words say it")
    func standingTone() {
        #expect(Look.tone(of: .leading) == .success)
        #expect(Look.tone(of: .won) == .success)
        #expect(Look.tone(of: .outbid) == .warning)
        #expect(Look.tone(of: .lost) == .warning)
    }

    @Test("A change in how the person stands is announced in the app's words and written, never the words")
    func standingAnnounced() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        Look.standingChanged(
            .outbid,
            words: Self.words,
            locale: Locale(identifier: "en"),
            announcer: Announcer { heard.announce($0) },
            events: BidPanelEvents(log: log.log)
        )
        Look.standingChanged(
            nil,
            words: Self.words,
            locale: Locale(identifier: "en"),
            announcer: Announcer { heard.announce($0) },
            events: BidPanelEvents(log: log.log)
        )
        #expect(heard.words == ["You've been outbid"])
        #expect(log.written == [
            Written(.debug, "standingChanged standing=outbid"), Written(.debug, "standingChanged standing=none")
        ])
    }

    @Test("A change in the reserve is announced in the app's words and written")
    func reserveAnnounced() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        Look.reserveChanged(
            .met,
            words: Self.words,
            locale: Locale(identifier: "en"),
            announcer: Announcer { heard.announce($0) },
            events: BidPanelEvents(log: log.log)
        )
        #expect(heard.words == ["Reserve met"])
        #expect(log.written == [Written(.debug, "reserveChanged reserve=met")])
    }

    @Test("Placing runs the app's action with the bid; a failure is written with its kind, never the amount")
    func placing() async {
        let log = ComponentLog()
        let events = BidPanelEvents(log: log.log)
        var placed: [Price] = []
        let failedFirst = await Look.place(Self.rupees(13_000), events: events) { placed.append($0) }
        let failedThen = await Look.place(Self.rupees(13_500), events: events) { _ in throw Failure() }
        #expect(!failedFirst && failedThen)
        #expect(placed == [Self.rupees(13_000)])
        #expect(log.written.map(\.level) == [.info, .error])
        #expect(log.written.first == Written(.info, "placed"))
        #expect(!log.sink.entries.contains { $0.message.contains("13") }, "never an amount")
    }

    @Test("Asking, confirming and cancelling are written at info; a refusal at warning, with its reason")
    func confirming() {
        let log = ComponentLog()
        let events = BidPanelEvents(log: log.log)
        events.placeTapped()
        events.confirmed()
        events.cancelled()
        events.refused(.other)
        #expect(log.written == [
            Written(.info, "placeTapped"), Written(.info, "confirmed"), Written(.info, "cancelled"),
            Written(.warning, "refused reason=other")
        ])
    }

    @Test("While it's open, it offers the suggested bids and the field; once it ends, neither")
    func openAndEnded() {
        let open = AppliedAccessibilityReading.values(in: Self.face())
        #expect(open.contains(BidPanelLook.chooserAccessibility))
        let ended = AppliedAccessibilityReading.values(in: Self.face(at: Self.now.addingTimeInterval(4 * 3_600)))
        #expect(!ended.contains(BidPanelLook.chooserAccessibility))
        let won = AppliedAccessibilityReading.values(in: Self.face(Self.state(isClosed: true, standing: .won)))
        #expect(!won.contains(BidPanelLook.chooserAccessibility))
    }

    @Test("Its parts are read one by one, in order, and the bid count reads every digit with the app's noun")
    func readsItsParts() {
        let drawn = AppliedAccessibilityReading.values(in: Self.face())
        #expect(drawn.contains(BidPanelLook.summaryAccessibility))
        #expect(drawn.contains(CountText.accessibility(14, noun: Self.words.bids)))
    }

    @Test(
        "It draws whole in every theme, in either direction, open and ended",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let panels = VStack(spacing: 8) {
            Self.face(bid: Self.rupees(13_000))
            Self.face(Self.state(isClosed: true, reserve: .met, standing: .won))
        }
        .padding(20)
        try ComponentDirection.expectDraws(panels, width: 430, height: 560, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            BidPanelFace(
                state: Self.state(),
                now: Self.now,
                bid: .constant(Self.rupees(13_000)),
                suggestedBids: Self.suggestions,
                refusal: ValidationMessage(String("Bid at least ₹12,500"), reason: .tooShort),
                words: Self.words,
                placeBid: { _ in }
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Its words and amounts in each script show inside a narrow phone, in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let words = BidPanel.Words(
            currentBid: Text(verbatim: sample.label),
            bids: { _ in Text(verbatim: sample.label) },
            standing: { _ in LocalizedStringResource(stringLiteral: sample.title) },
            reserve: { _ in LocalizedStringResource(stringLiteral: sample.label) },
            maximumBid: Text(verbatim: sample.label),
            placeBid: Text(verbatim: sample.label)
        )
        let panel = BidPanelFace(
            state: Self.state(),
            now: Self.now,
            bid: .constant(nil),
            suggestedBids: Self.suggestions,
            refusal: nil,
            words: words,
            placeBid: { _ in }
        )
        try ComponentScripts.expectNativeDigits(
            panel,
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
