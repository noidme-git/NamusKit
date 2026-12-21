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

    static let addWords = Text(verbatim: "Add to cart")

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

    @Test("VoiceOver reads one button that opens the provider, offering the app's add while it can add")
    func reading() {
        let ready = ListingRowLook.accessibility(addTitle: Self.addWords, canAdd: true, isAdding: false)
        #expect(ready.activation == ViewAccessibility.ActionValue(ListingRowLook.Action.openProvider))
        #expect(ready.actions.map(\.name.spokenEnglish) == ["Add to cart"])
        #expect(ready.value == nil)
        let adding = ListingRowLook.accessibility(addTitle: Self.addWords, canAdd: false, isAdding: true)
        #expect(adding.actions.isEmpty)
        #expect(adding.value?.spokenEnglish == "In progress")
        let gone = ListingRowLook.accessibility(addTitle: Self.addWords, canAdd: false, isAdding: false)
        #expect(gone.actions.isEmpty)
        #expect(gone.value == nil)
        #expect(AppliedAccessibilityReading.values(in: Self.row()).contains(ready))
        #expect(AppliedAccessibilityReading.values(in: Self.row(isAdding: true)).contains(adding))
        #expect(AppliedAccessibilityReading.values(in: Self.row(isAvailable: false)).contains(gone))
    }

    @Test("It adds only while it's in stock and the app isn't adding it already")
    func canAdd() {
        #expect(ListingRowLook.canAdd(isAvailable: true, isAdding: false))
        #expect(!ListingRowLook.canAdd(isAvailable: false, isAdding: false))
        #expect(!ListingRowLook.canAdd(isAvailable: true, isAdding: true))
    }

    @Test("VoiceOver's double tap opens the provider and its action adds, each written at info by the row's index")
    func drawnActions() throws {
        let log = ComponentLog()
        let opened = HeldValue(0)
        let added = HeldValue(0)
        let drawn = DrawnAccessibility(
            Self.row(onAdd: { added.value += 1 }, onOpenProvider: { opened.value += 1 }).log(log.log)
        )
        try drawn.activate()
        try drawn.performAction(named: "Add to cart")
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

    @Test("Out of stock or adding, it offers no add, and an add asked for then runs nothing and writes nothing")
    func noAdd() throws {
        for row in [Self.row(isAvailable: false), Self.row(isAdding: true)] {
            #expect(throws: DrawnAccessibility.Missing.self) {
                try DrawnAccessibility(row).performAction(named: "Add to cart")
            }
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
        // The caption's label style draws its words a little in from the edge, so only being under counts.
        #expect(placement != .after && placement != .elsewhere)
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
