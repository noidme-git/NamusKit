import SwiftUI
import Testing
@testable import NamusKitUI

/// A deal for a while, on a card: the product, its price, the time to its real start or end, and how much is claimed,
/// each only as the app gives it, in the phase the moment puts it in.
@MainActor
struct DealCardTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = DealCardLook

    static let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
    static let hour: TimeInterval = 3_600

    static func product(
        stock: StockStatus = .inStock,
        isSponsored: Bool = false,
        price: Pricing = Pricing(amount: 899, currencyCode: "INR")
    ) -> ProductSummary {
        ProductSummary(
            id: "deal-kettle",
            title: Text(verbatim: "Steel kettle, 1.5 L"),
            price: price,
            originalPrice: Price(amount: 1_499, currencyCode: "INR"),
            stock: stock,
            isSponsored: isSponsored
        )
    }

    static let opening = DealCard.Opening(now.addingTimeInterval(2 * hour), label: Text(verbatim: "Starts in"))
    static let claim = DealCard.Claim(0.62, label: Text(verbatim: "Claimed"))
    static let endedText = Text(verbatim: "Deal ended")

    static func face(
        at moment: Date = now,
        ends: Date? = nil,
        stock: StockStatus = .inStock,
        opening: DealCard.Opening? = nil,
        claim: DealCard.Claim? = claim,
        isSponsored: Bool = false
    ) -> some View {
        DealCardFace(
            product: product(stock: stock, isSponsored: isSponsored),
            now: moment,
            opening: opening,
            ends: ends ?? now.addingTimeInterval(5 * hour),
            endedText: endedText,
            claim: claim
        ) {}
        .frame(width: 220)
    }

    @Test("Its phase is the moment's: before its start, live, almost gone from the app's stock, sold out, ended")
    func phases() {
        let ends = Self.now.addingTimeInterval(5 * Self.hour)
        let opens = Self.now.addingTimeInterval(2 * Self.hour)
        func phase(_ moment: Date, opens: Date? = nil, stock: StockStatus = .inStock) -> DealCardPhase {
            Look.phase(at: moment, opens: opens, ends: ends, stock: stock)
        }
        #expect(phase(Self.now, opens: opens) == .upcoming)
        #expect(phase(opens, opens: opens) == .live, "live from its start")
        #expect(phase(Self.now) == .live)
        #expect(phase(Self.now, stock: .limited(remaining: 3)) == .almostGone)
        #expect(phase(Self.now, stock: .limited(remaining: 0)) == .soldOut, "none left is sold out")
        #expect(phase(Self.now, stock: .outOfStock) == .soldOut)
        #expect(phase(Self.now, stock: .unavailableHere) == .soldOut, "it can't be had here either")
        #expect(phase(ends) == .ended, "ended at its end")
        #expect(phase(ends, stock: .outOfStock) == .ended, "an ended deal says so, whatever is left")
        #expect(phase(Self.now, opens: Self.now.addingTimeInterval(-Self.hour)) == .live, "a start passed is live")
    }

    @Test("It counts down only to the real start or the real end, and shows the claimed share only once it's open")
    func whatEachPhaseShows() {
        #expect(Look.countdown(in: .upcoming) == .toStart)
        #expect(Look.countdown(in: .live) == .toEnd)
        #expect(Look.countdown(in: .almostGone) == .toEnd)
        #expect(Look.countdown(in: .ended) == .toEnd, "which shows the app's words for the end")
        #expect(Look.countdown(in: .soldOut) == nil, "nothing to hurry for")
        #expect(!Look.showsClaim(in: .upcoming))
        #expect(DealCardPhase.allCases.filter { $0 != .upcoming }.allSatisfy(Look.showsClaim(in:)))
        #expect(Look.showsStock(in: .almostGone) && Look.showsStock(in: .soldOut))
        #expect(!Look.showsStock(in: .live) && !Look.showsStock(in: .upcoming) && !Look.showsStock(in: .ended))
    }

    @Test("It redraws at its start and at its end, the moments its phase changes, and no other")
    func schedule() {
        let opens = Self.now.addingTimeInterval(2 * Self.hour)
        let ends = Self.now.addingTimeInterval(5 * Self.hour)
        let before = Array(Look.schedule(opens: opens, ends: ends).entries(from: Self.now, mode: .normal))
        #expect(before == [Self.now, opens, ends])
        let live = Array(Look.schedule(opens: opens, ends: ends).entries(from: opens, mode: .normal))
        #expect(live == [opens, ends])
        let over = Array(Look.schedule(opens: nil, ends: ends).entries(from: ends, mode: .normal))
        #expect(over == [ends])
    }

    @Test("Opening it writes the product redacted, then runs the app's action; its phase is written at debug")
    func logs() {
        let log = ComponentLog()
        let events = DealCardEvents(log: log.log)
        var opened = 0
        Look.open("deal-kettle", events: events) { opened += 1 }
        events.phaseChanged(.almostGone)
        #expect(opened == 1)
        #expect(log.written == [
            Written(.info, "opened item=<redacted>"), Written(.debug, "phaseChanged phase=almostGone")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("deal-kettle") })
    }

    @Test("Drawn, it writes its phase as it appears")
    func phaseWrittenOnAppear() {
        let log = ComponentLog()
        _ = AppliedAccessibilityReading.values(in: Self.face(stock: .limited(remaining: 2)).log(log.log))
        #expect(log.written.contains(Written(.debug, "appeared phase=almostGone")))
    }

    @Test("Drawn, it reads a countdown while it runs and none once it's sold out; its photo is left out")
    func drawn() {
        let live = AppliedAccessibilityReading.values(in: Self.face())
        #expect(live.contains(Look.photoAccessibility))
        #expect(live.contains { $0.label.words?.english == "Time left" }, "the countdown")
        let soldOut = AppliedAccessibilityReading.values(in: Self.face(stock: .outOfStock))
        #expect(!soldOut.contains { $0.label.words?.english == "Time left" })
    }

    @Test("Drawn, it reads one price with the price before it and the discount; a range or a period with neither")
    func pricing() throws {
        func words(_ price: Pricing) -> [AccessibilityWords] {
            let face = DealCardFace(
                product: Self.product(price: price),
                now: Self.now,
                opening: nil,
                ends: Self.now.addingTimeInterval(5 * Self.hour),
                endedText: Self.endedText,
                claim: nil
            ) {}
            return AppliedAccessibilityReading.values(in: face.frame(width: 220)).map(AccessibilityWords.init)
        }
        let single = words(Pricing(amount: 899, currencyCode: "INR"))
        #expect(single.contains { $0.label == "Original price 1,499 Indian rupees" })
        let range = try #require(Pricing(
            price: Price(amount: 899, currencyCode: "INR"),
            highestPrice: Price(amount: 1_299, currencyCode: "INR")
        ))
        let ranged = words(range)
        #expect(ranged.contains { $0.label == "From 899 Indian rupees to 1,299 Indian rupees" })
        #expect(!ranged.contains { $0.label?.hasPrefix("Original price") == true }, "no one price to strike")
        let weekly = words(Pricing(amount: 899, currencyCode: "INR", period: .week))
        #expect(weekly.contains { $0.label == "899 Indian rupees a week" })
        #expect(!weekly.contains { $0.label?.hasPrefix("Original price") == true })
    }

    @Test("Once it has ended, it shows the app's words for the end, whatever is left")
    func endedShowsTheAppsWords() {
        // The countdown reads the system's clock, so the deal ends at a moment that has passed.
        let past = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let card = Self.face(at: past.addingTimeInterval(Self.hour), ends: past)
        let ended = AppliedAccessibilityReading.values(in: card)
        #expect(ended.contains { $0.value == .given(Self.endedText) })
    }

    @Test("Before its start, the time to it is read by the app's words for the wait, never as time left")
    func upcomingReadsTheAppsWords() throws {
        let upcoming = AppliedAccessibilityReading.values(in: Self.face(opening: Self.opening))
        // Read inner views first: the countdown's own name, "Time left", comes before the words around it that
        // replace it, so every one of them must sit inside the app's words for the wait.
        let named = try #require(upcoming.firstIndex(of: Look.startAccessibility(Text(verbatim: "Starts in"))))
        let timesLeft = upcoming.indices.filter { upcoming[$0].label.words?.english == "Time left" }
        #expect(!timesLeft.isEmpty && timesLeft.allSatisfy { $0 < named }, "the app's words name the time")
        #expect(Look.shownShare(0.629) == 0.62, "a share is rounded down")
        #expect(Look.shownShare(1.4) == 1 && Look.shownShare(-1) == 0 && Look.shownShare(.nan) == 0)
    }

    @Test("Its photo takes a product photo's shape from the theme, as a product card's does")
    func photoShape() throws {
        func drawn(_ tokens: ProductCardTokens) throws -> Pixels {
            // Sold out, so no countdown moves between the two drawings.
            let card = Self.face(stock: .outOfStock).componentTokens(\.productCard, tokens)
            return try ComponentDirection.draw(card, in: .solid, direction: .leftToRight)
        }
        let square = try drawn(ProductCardTokens())
        let tall = try drawn(ProductCardTokens(imageAspectRatio: 0.5))
        // 220 points wide: a photo twice as tall as it's wide adds 220 points, 440 pixels at twice the scale.
        #expect(abs(tall.height - square.height - 440) <= 2)
    }

    @Test("A sponsored deal is always labelled")
    func sponsored() {
        let sponsored = AppliedAccessibilityReading.values(in: Self.face(isSponsored: true))
        let plain = AppliedAccessibilityReading.values(in: Self.face())
        #expect(sponsored.count > plain.count, "the sponsored mark")
    }

    @Test(
        "It draws whole in every theme, in either direction, in each phase",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let cards = HStack(alignment: .top, spacing: 8) {
            Self.face(opening: Self.opening)
            Self.face(stock: .limited(remaining: 3))
            Self.face(at: Self.now.addingTimeInterval(6 * Self.hour))
        }
        .padding(20)
        try ComponentDirection.expectDraws(cards, width: 716, height: 400, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            DealCard(
                Self.product(stock: .limited(remaining: 3)),
                ends: Self.now,
                endedText: Self.endedText,
                claimed: Self.claim
            ) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Its title and its words in each script show whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // Sold out, it shows no countdown, whose time the system's clock moves between the drawings compared.
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            DealCardFace(
                product: ProductSummary(id: "s", title: title, price: nil, stock: .outOfStock, isSponsored: false),
                now: Self.now,
                opening: nil,
                ends: Self.now.addingTimeInterval(2 * Self.hour),
                endedText: Text(verbatim: sample.label),
                claim: DealCard.Claim(0.4, label: Text(verbatim: sample.label))
            ) {}
        }
    }
}
