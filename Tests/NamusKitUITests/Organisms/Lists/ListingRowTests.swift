import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// One provider's offer for a product, in a list of the others: its price, delivery, provider and rating read as one
/// button that opens the provider, the app's add button beside them, a featured offer, one out of stock, one adding,
/// and what it writes.
@MainActor
struct ListingRowTests {
    typealias Written = LogCoverageTests.Written

    static let addWords = Text(verbatim: "Add to Cart")

    static func row(
        provider: Text = Text(verbatim: "Sold by Corner Shop"),
        addTitle: Text = addWords,
        highlight: Highlight? = nil,
        isAvailable: Bool = true,
        isAdding: Bool = false,
        onAdd: @escaping () -> Void = {},
        onOpenProvider: @escaping () -> Void = {}
    ) -> some View {
        ListingRow(
            price: Price(amount: 79_900, currencyCode: "INR"),
            delivery: DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery")),
            provider: provider,
            rating: RatingSummary(average: 4.3, count: 1_204),
            highlight: highlight,
            addTitle: addTitle,
            index: 2,
            isAvailable: isAvailable,
            isAdding: isAdding,
            onAdd: onAdd,
            onOpenProvider: onOpenProvider
        )
        .frame(width: 360)
    }

    @Test("VoiceOver reads one button that opens the provider, then the add button by the app's words")
    func reading() {
        let provider = Text(verbatim: "Sold by Corner Shop")
        let offer = ListingRowLook.offerAccessibility(provider: provider)
        #expect(offer.activation == ViewAccessibility.ActionValue(ListingRowLook.Action.openProvider))
        #expect(offer.actions.isEmpty, "the add is a button of its own")
        #expect(offer.value == nil)
        let add = ListingRowLook.addAccessibility(addTitle: Self.addWords, isAdding: false)
        #expect(add.label.words?.spokenEnglish == "Add to Cart")
        #expect(add.inputLabels.map(\.spokenEnglish) == ["Add to Cart"])
        #expect(add.activation == ViewAccessibility.ActionValue(ListingRowLook.Action.add))
        #expect(add.value == nil)
        let adding = ListingRowLook.addAccessibility(addTitle: Self.addWords, isAdding: true)
        #expect(adding.value?.spokenEnglish == "In progress")
        let ready = AppliedAccessibilityReading.values(in: Self.row(provider: provider))
        #expect(ready.contains(offer))
        #expect(ready.contains(add))
        let busy = AppliedAccessibilityReading.values(in: Self.row(provider: provider, isAdding: true))
        #expect(busy.contains(offer))
        #expect(busy.contains(adding))
        let outOfStock = AppliedAccessibilityReading.values(in: Self.row(provider: provider, isAvailable: false))
        #expect(outOfStock.contains(offer))
        #expect(!outOfStock.contains { $0.activation == add.activation }, "no add button")
    }

    @Test("Voice Control knows the offer by the provider's words, not its whole reading")
    func voiceControlName() {
        let applied = AppliedAccessibilityReading.values(in: Self.row(provider: Text(verbatim: "Sold by Corner Shop")))
        #expect(applied.contains { $0.inputLabels.map(\.spokenEnglish) == ["Sold by Corner Shop"] })
    }

    /// The add button was hidden from VoiceOver, its add offered only as an action on the offer, so Voice Control's
    /// "Tap Add to Cart", Full Keyboard Access and VoiceOver found no button by the words it shows.
    @Test("Drawn, the add button is a button of its own, by the app's words, which Voice Control answers to; it adds")
    func addButton() throws {
        let log = ComponentLog()
        let added = HeldValue(0)
        let drawn = DrawnAccessibility(Self.row(onAdd: { added.value += 1 }).log(log.log))
        try drawn.activate(named: "Add to Cart")
        #expect(added.value == 1)
        #expect(drawn.applied.contains { $0.inputLabels.map(\.spokenEnglish) == ["Add to Cart"] })
        let own = log.sink.entries.filter { $0.category == ListingRowEvents.category }
        #expect(own.map(Written.init) == [Written(.info, "addTapped index=2")])
        #expect(throws: DrawnAccessibility.Missing.self, "no second add on the offer") {
            try drawn.performAction(named: "Add to Cart")
        }
    }

    @Test("Drawn, while the app adds the offer its add button reads \"In progress\", and adds nothing more")
    func addButtonWhileAdding() throws {
        let added = HeldValue(0)
        let drawn = DrawnAccessibility(Self.row(isAdding: true, onAdd: { added.value += 1 }))
        let add = try #require(drawn.applied.first { $0.label.words?.spokenEnglish == "Add to Cart" })
        #expect(add.value?.spokenEnglish == "In progress")
        try drawn.activate(named: "Add to Cart")
        #expect(added.value == 0)
    }

    @Test("It adds only while it's in stock and the app isn't adding it already")
    func canAdd() {
        #expect(ListingRowLook.canAdd(isAvailable: true, isAdding: false))
        #expect(!ListingRowLook.canAdd(isAvailable: false, isAdding: false))
        #expect(!ListingRowLook.canAdd(isAvailable: true, isAdding: true))
    }

    @Test("Activating the offer opens the provider and the add button adds, each written at info by the row's index")
    func drawnActions() throws {
        let log = ComponentLog()
        let opened = HeldValue(0)
        let added = HeldValue(0)
        let drawn = DrawnAccessibility(
            Self.row(onAdd: { added.value += 1 }, onOpenProvider: { opened.value += 1 }).log(log.log)
        )
        try drawn.activate { $0.inputLabels.map(\.spokenEnglish) == ["Sold by Corner Shop"] }
        try drawn.activate(named: "Add to Cart")
        #expect(opened.value == 1)
        #expect(added.value == 1)
        let own = log.sink.entries.filter { $0.category == ListingRowEvents.category }
        #expect(own.map(Written.init) == [
            Written(.info, "providerOpened index=2"),
            Written(.info, "addTapped index=2")
        ])
        for words in ["79", "₹", "Corner", "4.3", "Free"] {
            #expect(log.sink.entries.allSatisfy { !$0.message.contains(words) }, "\(words)")
        }
    }

    @Test("Out of stock it has no add button, and an add asked for while it can't add runs nothing and writes nothing")
    func noAdd() throws {
        #expect(throws: DrawnAccessibility.Missing.self) {
            try DrawnAccessibility(Self.row(isAvailable: false)).activate(named: "Add to Cart")
        }
        let log = ComponentLog()
        let ran = HeldValue<[ListingRowLook.Action]>([])
        ListingRowLook.run(.add, index: 0, canAdd: false, events: ListingRowEvents(log: log.log)) {
            ran.value.append($0)
        }
        #expect(ran.value.isEmpty)
        #expect(log.written.isEmpty)
    }

    @Test("The app adding it is announced once, as it starts")
    func addingAnnounced() {
        let heard = HeardAnnouncements()
        let english = Locale(identifier: "en")
        ListingRowLook.addingChanged(true, locale: english, announcer: Announcer { heard.announce($0) })
        ListingRowLook.addingChanged(false, locale: english, announcer: Announcer { heard.announce($0) })
        #expect(heard.words == ["In progress"])
    }

    /// The provider's words are red and the add button's blue: the button stands past the words' trailing end,
    /// level with the offer's lines, and wholly under them at accessibility sizes.
    @Test(
        "The app's add button sits after the row's words, and under them at accessibility sizes",
        arguments: ComponentDirection.directions
    )
    func addBesideWords(direction: LayoutDirection) throws {
        let row = Self.row(
            provider: ComponentDirection.probe(ComponentDirection.red),
            addTitle: ComponentDirection.probe(ComponentDirection.blue)
        )
        let standard = try ComponentDirection.draw(row, in: .solid, direction: direction)
        let words = try #require(standard.columnSpan(showing: ComponentDirection.red))
        let add = try #require(standard.columnSpan(showing: ComponentDirection.blue))
        let isAfter = direction == .leftToRight ? add.lowerBound > words.upperBound : add.upperBound < words.lowerBound
        #expect(isAfter, "\(direction)")
        let wordRows = try #require(standard.rowSpan(showing: ComponentDirection.red))
        let addRows = try #require(standard.rowSpan(showing: ComponentDirection.blue))
        #expect(addRows.lowerBound < wordRows.upperBound, "beside the lines, not under them, \(direction)")
        let large = try ComponentDirection.draw(
            row.environment(\.dynamicTypeSize, .accessibility3),
            in: .solid,
            direction: direction
        )
        let stackedWords = try #require(large.rowSpan(showing: ComponentDirection.red))
        let stackedAdd = try #require(large.rowSpan(showing: ComponentDirection.blue))
        #expect(stackedAdd.lowerBound > stackedWords.upperBound, "under the words, \(direction)")
    }

    @Test("Out of stock, the add button goes; a featured offer's highlight shows above the provider")
    func outOfStockAndFeatured() throws {
        let blue = ComponentDirection.probe(ComponentDirection.blue)
        let gone = try ComponentDirection.draw(
            Self.row(addTitle: blue, isAvailable: false),
            in: .solid,
            direction: .leftToRight
        )
        #expect(gone.centreColumn(of: ComponentDirection.blue) == nil)
        let featured = try ComponentDirection.draw(
            Self.row(
                provider: ComponentDirection.probe(ComponentDirection.blue),
                highlight: Highlight(ComponentDirection.probe(ComponentDirection.red))
            ),
            in: .solid,
            direction: .leftToRight
        )
        let placement = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: featured,
            direction: .leftToRight,
            tolerance: PartPlacement.textTolerance
        )
        // The provider's words start where the highlight's do, as the price's and the delivery's do: room for marks
        // above and below the line, none at its sides.
        #expect(placement == .below(.leading), "\(placement)")
    }

    @Test(
        "Its words in Hindi, Tamil and Telugu show inside a narrow phone at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            ListingRow(
                price: Price(amount: 79_900, currencyCode: "INR"),
                delivery: DeliveryEstimate(isDeliverable: true, title: Text(verbatim: sample.title)),
                provider: Text(verbatim: sample.label),
                rating: RatingSummary(average: 4.3, count: 1_204),
                highlight: Highlight(Text(verbatim: sample.label)),
                addTitle: Text(verbatim: sample.title),
                index: 0,
                onAdd: {},
                onOpenProvider: {}
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
