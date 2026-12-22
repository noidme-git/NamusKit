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
        ended: Text(verbatim: "Auction ended"),
        maximumBid: Text(verbatim: "Your maximum bid"),
        placeBid: Text(verbatim: "Place bid")
    )

    static func face(_ state: AuctionState = state(), at moment: Date = now, bid: Price? = nil) -> some View {
        BidPanelFace(state: state, now: moment, bid: .constant(bid), suggestedBids: suggestions, words: words) { _ in
            nil
        }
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
        // A least next bid that came through a Double, 0.1 + 0.2, is the 0.3 typed, as every price compares.
        let drifted = AuctionState(
            currentBid: nil,
            bidCount: 0,
            endDate: Self.now.addingTimeInterval(3_600),
            minimumNextBid: Price(amount: Decimal(0.1 + 0.2), currencyCode: "INR")
        )
        #expect(can(Self.rupees(Decimal(string: "0.3")!), drifted), "the least next bid, settled")
        // Decimal(20.01) is 20.01000000000000512: the 20.01 typed, which the field and the prompt both show, is it.
        let typedOver = Self.state(minimum: Decimal(20.01 as Double))
        #expect(can(Self.rupees(Decimal(string: "20.01")!), typedOver), "the least next bid, as shown")
    }

    @Test("The field's prompt is the least next bid in digits alone, the currency's symbol beside them")
    func prompt() {
        #expect(Look.promptText(Self.rupees(2_000)).words(in: Locale(identifier: "en_IN")) == "2,000")
        #expect(Look.promptText(Self.rupees(Decimal(string: "12499.5")!)).words(in: Locale(identifier: "en_IN"))
            == "12,499.50")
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
        let first = await Look.place(Self.rupees(13_000), events: events) { placed.append($0); return nil }
        let then = await Look.place(Self.rupees(13_500), events: events) { _ in throw Failure() }
        #expect(first.problem == nil)
        #expect(then.problem?.reason == .other, "the kit's words for a failure show under the field")
        #expect(placed == [Self.rupees(13_000)])
        #expect(log.written.map(\.level) == [.info, .error])
        #expect(log.written.first == Written(.info, "placed"))
        #expect(!log.sink.entries.contains { $0.message.contains("13") }, "never an amount")
    }

    /// A refused bid was written as placed, then refused, and played the success haptic before the warning.
    @Test("A bid the app refuses is written as refused, with the kind of problem, and never as placed")
    func refused() async {
        let log = ComponentLog()
        let reason = ValidationMessage(String(LogCoverageTests.appText), reason: .tooShort)
        let refused = await Look.place(Self.rupees(13_000), events: BidPanelEvents(log: log.log)) { _ in reason }
        #expect(refused.problem?.reason == .tooShort, "the app's reason shows under the field")
        #expect(log.written == [Written(.warning, "refused reason=tooShort")])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) }, "never the app's words")
        let again = await Look.place(Self.rupees(13_000), events: BidPanelEvents(log: log.log)) { _ in reason }
        #expect(again.problem != nil)
        #expect(log.written.count == 2, "each refusal is written, the same reason again too")
    }

    @Test("Confirming writes it and gives the bid to place, only while the auction is open and nothing is placing")
    func confirming() {
        let log = ComponentLog()
        let events = BidPanelEvents(log: log.log)
        let bid = Self.rupees(13_000)
        func confirm(_ state: AuctionState = Self.state(), at time: Date = Self.now, placing: Bool = false) -> Price? {
            Look.confirm(bid, state: state, at: time, isPlacing: placing, events: events)
        }
        events.placeTapped()
        #expect(confirm() == bid)
        #expect(confirm(Self.state(isClosed: true)) == nil, "closed by the app's server while it asked")
        #expect(confirm(at: Self.now.addingTimeInterval(4 * 3_600)) == nil, "its end passed while it asked")
        #expect(confirm(placing: true) == nil, "a bid is already being placed")
        events.cancelled()
        #expect(log.written == [
            Written(.info, "placeTapped"), Written(.info, "confirmed"), Written(.info, "cancelled")
        ])
    }

    @Test("The question shows while there's a bid to confirm and the auction is open; it goes as the auction ends")
    func questionGoesAtTheEnd() {
        let confirming = HeldValue<Price?>(Self.rupees(13_000))
        #expect(Look.isPresented(confirming.binding, isOpen: true).wrappedValue)
        #expect(!Look.isPresented(confirming.binding, isOpen: false).wrappedValue)
        Look.isPresented(confirming.binding, isOpen: true).wrappedValue = false
        #expect(confirming.value == nil, "dismissing it lets the bid go")
        #expect(!Look.isPresented(confirming.binding, isOpen: true).wrappedValue)
    }

    @Test("While it's open, it offers the suggested bids and the field; once it ends, neither")
    func openAndEnded() {
        // The field, read by its label and the currency's name: the chooser's group reads as the action bar's does,
        // so it can't tell them.
        let field = FormFieldLook.inputAccessibility(
            label: Self.words.maximumBid,
            isRequired: false,
            error: nil,
            unit: Text(verbatim: "Indian rupees")
        )
        func reading(_ face: some View) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(in: face.environment(\.locale, Locale(identifier: "en_IN")))
        }
        #expect(reading(Self.face()).contains(field))
        #expect(!reading(Self.face(at: Self.now.addingTimeInterval(4 * 3_600))).contains(field))
        #expect(!reading(Self.face(Self.state(isClosed: true, standing: .won))).contains(field))
    }

    @Test("Ended, it's still the action bar, its summary alone in the bar's chrome")
    func endedIsTheActionBar() {
        func bars(in face: some View) -> Int {
            AppliedAccessibilityReading.values(in: face).filter { $0 == ActionBarLook.accessibility }.count
        }
        let open = bars(in: Self.face())
        #expect(bars(in: Self.face(Self.state(isClosed: true, standing: .won))) == open - 1, "the chooser's group goes")
        #expect(bars(in: Self.face(at: Self.now.addingTimeInterval(4 * 3_600))) == open - 1)
    }

    @Test("Past its end, the countdown shows the app's words for the end")
    func endedShowsTheAppsWords() {
        // The countdown reads the system's clock, so the auction ends at a moment that has passed.
        let past = Date(timeIntervalSinceReferenceDate: 700_000_000)
        var state = Self.state()
        state.endDate = past
        let ended = AppliedAccessibilityReading.values(in: Self.face(state, at: past.addingTimeInterval(60)))
        #expect(ended.contains { $0.value == .given(Text(verbatim: "Auction ended")) })
    }

    @Test("Its parts are read one by one, in order, and the bid count reads every digit with the app's noun")
    func readsItsParts() {
        let drawn = AppliedAccessibilityReading.values(in: Self.face())
        #expect(drawn.contains(BidPanelLook.summaryAccessibility))
        #expect(drawn.contains(CountText.accessibility(14, noun: { Self.words.bids($0) })))
    }

    /// The highest bid jumped from one amount to the next as another person bid, unless the app animated its whole
    /// state. The Mac draws no animation off screen, so the choice is read where the panel's source makes it.
    @Test("The highest bid rolls to the next as the app's state changes, timed by the theme's motion")
    func highestBidRolls() throws {
        let path = "Organisms/Controls/BidPanel.swift"
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        let code = KitSources.code(of: file.text)
        #expect(code.contains(/PriceText\(current, emphasis: \.prominent\)\s*\.motion\(\.standard, value: current\)/))
        #expect(try ContentTransitionSources.changesNumbersThroughTheOwner("Molecules/Text/PriceText.swift"))
    }
}
