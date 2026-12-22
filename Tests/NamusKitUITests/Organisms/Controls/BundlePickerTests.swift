import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The app's add, as the bundle picker tests stand in for it: it counts the adds it's asked for, then waits until the
/// test lets it finish.
@MainActor
final class BundleAddGate {
    /// How many adds the app was asked for.
    private(set) var asked = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// The app's add: what a picker runs as its `onAdd`.
    func add() async {
        asked += 1
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
        }
    }

    /// Lets every add waiting finish.
    func finish() {
        let resumed = waiting
        waiting = []
        for continuation in resumed {
            continuation.resume()
        }
    }
}

@MainActor
struct BundlePickerTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = BundlePickerLook

    static func product(
        _ id: String,
        _ name: String,
        rupees: Decimal,
        stock: StockStatus = .inStock
    ) -> ProductSummary {
        ProductSummary(
            id: id,
            title: Text(verbatim: name),
            image: ImageReference(id: id, accessibilityLabel: Text(verbatim: name)),
            price: Price(amount: rupees, currencyCode: "INR"),
            stock: stock,
            isSponsored: false
        )
    }

    /// The item a person is looking at.
    static let phone = product("phone", "Phone", rupees: 14_999)
    /// What the app suggests with it: a case, a charger, and a cable that's out of stock.
    static let suggestions = [
        product("case", "Phone case", rupees: 499),
        product("charger", "Charger", rupees: 999),
        product("cable", "Cable", rupees: 299, stock: .outOfStock)
    ]
    /// The bundle's rows: the item first, then the suggestions.
    static var items: [ProductSummary] {
        [phone] + suggestions
    }

    /// A picker of the phone and `suggestions`, with `chosen` held as the app holds it, adding through `gate`.
    static func picker(
        chosen: HeldValue<Set<ProductSummary.ID>>,
        suggestions: [ProductSummary] = BundlePickerTests.suggestions,
        gate: BundleAddGate = BundleAddGate(),
        actionTitle: String = "Add 2 to cart"
    ) -> BundlePicker {
        BundlePicker(
            String("Bought together"),
            item: phone,
            suggestions: suggestions,
            chosen: chosen.binding,
            total: Text(verbatim: "Total ₹15,998"),
            actionTitle: Text(verbatim: actionTitle)
        ) {
            await gate.add()
        }
    }

    @Test("The viewed item is always in; a suggestion is in while it's chosen, and never while it can't be bought")
    func chosenRows() {
        let chosen: Set<ProductSummary.ID> = ["charger", "cable"]
        #expect(Self.items.indices.map { Look.isChosen(at: $0, in: Self.items, chosen: chosen) } == [
            true, false, true, false
        ])
        #expect(Self.items.indices.map { Look.canChoose(at: $0, in: Self.items) } == [false, true, true, false])
        #expect(Look.count(of: Self.items, chosen: chosen) == 2, "the phone and the charger; the cable can't be had")
        #expect(Look.count(of: Self.items, chosen: []) == 1, "only the item itself")
        #expect(Look.count(of: Self.items, chosen: ["case", "charger"]) == 3, "everything that can be had")
        #expect(Look.count(of: Self.items, chosen: ["phone"]) == 1, "the item counts once, chosen or not")
    }

    @Test("Toggling a suggestion chooses it or takes it out, written at info by its row; the item and the unsold stay")
    func toggle() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<ProductSummary.ID>>([])
        let events = BundlePickerEvents(log: log.log)
        Look.toggle("case", isOn: true, in: Self.items, chosen: chosen.binding, events: events)
        #expect(chosen.value == ["case"])
        Look.toggle("case", isOn: false, in: Self.items, chosen: chosen.binding, events: events)
        #expect(chosen.value.isEmpty)
        Look.toggle("phone", isOn: false, in: Self.items, chosen: chosen.binding, events: events)
        Look.toggle("cable", isOn: true, in: Self.items, chosen: chosen.binding, events: events)
        Look.toggle("elsewhere", isOn: true, in: Self.items, chosen: chosen.binding, events: events)
        #expect(chosen.value.isEmpty, "the item, an item out of stock and one the picker lacks change nothing")
        #expect(log.written == [
            Written(.info, "toggled index=1 isOn=true"),
            Written(.info, "toggled index=1 isOn=false")
        ])
    }

    /// The picker drew a chosen suggestion gone out of stock unticked and left it out of its count, while the app's
    /// total, its button's words and its add still took it from `chosen`: what people read wasn't what the app charged.
    @Test("What can't be chosen is out of the bundle: a suggestion that can't be bought, the item, an unknown ID")
    func unchoosable() {
        let held: Set<ProductSummary.ID> = ["charger", "cable", "phone", "elsewhere"]
        #expect(Look.unchoosable(in: held, among: Self.items) == ["cable", "phone", "elsewhere"])
        #expect(Look.unchoosable(in: ["case", "charger"], among: Self.items).isEmpty, "both can be bought")
        #expect(Look.unchoosable(in: [], among: Self.items).isEmpty)
    }

    @Test("Drawn with a chosen suggestion that can't be bought, the picker takes it out of the app's chosen")
    func dropsUnchoosableAsItShows() {
        let soldOut = HeldValue<Set<ProductSummary.ID>>(["cable"])
        _ = Stage(Self.picker(chosen: soldOut).frame(width: 360))
        #expect(soldOut.value.isEmpty, "the cable is out of stock, so the app's total and words can't count it")
        let mixed = HeldValue<Set<ProductSummary.ID>>(["charger", "cable", "elsewhere"])
        _ = Stage(Self.picker(chosen: mixed).frame(width: 360))
        #expect(mixed.value == ["charger"], "what can be bought stays chosen")
    }

    @Test("A chosen suggestion that goes out of stock while the picker shows is taken out of the app's chosen")
    func dropsWhatGoesOutOfStock() {
        let chosen = HeldValue<Set<ProductSummary.ID>>(["case", "charger"])
        let stage = Stage(Self.picker(chosen: chosen).frame(width: 360))
        #expect(chosen.value == ["case", "charger"], "both can be bought")
        var soldOut = Self.suggestions
        soldOut[0].stock = .outOfStock
        stage.show(Self.picker(chosen: chosen, suggestions: soldOut).frame(width: 360))
        #expect(chosen.value == ["charger"], "the case sold out")
    }

    @Test("Add starts the app's work once at a time, written at info with how many items it adds, never a price")
    func add() {
        var work = BundlePickerWork()
        let log = ComponentLog()
        let events = BundlePickerEvents(log: log.log)
        #expect(Look.add(work: &work, count: 2, events: events))
        #expect(work.isAdding && work.pending == 1)
        #expect(!Look.add(work: &work, count: 2, events: events), "one add at a time")
        work.end()
        #expect(!work.isAdding && work.pending == nil)
        #expect(Look.add(work: &work, count: 3, events: events))
        #expect(work.pending == 2, "adding again is new work, so the picker's task starts again")
        #expect(log.written == [Written(.info, "addTapped count=2"), Written(.info, "addTapped count=3")])
    }

    @Test("VoiceOver reads Add by the app's words, with In progress as its value while the app adds")
    func addAccessibility() {
        let idle = Look.addAccessibility(title: Text(verbatim: "Add 2 to cart"), isAdding: false)
        #expect(AccessibilityWords(idle).label == "Add 2 to cart" && AccessibilityWords(idle).value == nil)
        #expect(idle.activation == ViewAccessibility.ActionValue(BundlePickerAction.add))
        let adding = Look.addAccessibility(title: Text(verbatim: "Add 2 to cart"), isAdding: true)
        #expect(AccessibilityWords(adding).value == "In progress")
        let group = Look.accessibility(title: Text(verbatim: "Bought together"))
        #expect(group.element == .container && AccessibilityWords(group).label == "Bought together")
        #expect(Look.stripAccessibility.isHidden, "the photos and their plus marks repeat the rows")
    }

    @Test("Drawn, it's a group named by its title, its photos hidden, then a toggle a row, then Add by the app's words")
    func drawn() throws {
        let picker = Self.picker(chosen: HeldValue(["charger"])).frame(width: 360)
        let values = AppliedAccessibilityReading.values(in: picker)
        #expect(values.contains(Look.accessibility(title: Text(verbatim: "Bought together"))))
        #expect(values.contains(Look.stripAccessibility))
        let toggles = values.filter { $0.traits.contains(.isToggle) }
        #expect(toggles.map { $0.traits.contains(.isSelected) } == [true, false, true, false], "the item always on")
        let add = try #require(values.first { $0.activation == ViewAccessibility.ActionValue(BundlePickerAction.add) })
        #expect(AccessibilityWords(add).label == "Add 2 to cart")
        let addIndex = try #require(values.firstIndex(of: add))
        let lastToggle = try #require(values.lastIndex { $0.traits.contains(.isToggle) })
        #expect(addIndex > lastToggle, "Add after the rows")
    }

    @Test("Activating Add runs the app's add once, announced In progress, its value so until the app is done")
    func adding() async throws {
        let gate = BundleAddGate()
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            Self.picker(chosen: HeldValue(["charger"]), gate: gate)
                .frame(width: 360)
                .log(log.log)
                .environment(\.announcer, Announcer { heard.announce($0) })
        )
        try drawn.activate(named: "Add 2 to cart")
        for _ in 0..<20 where gate.asked == 0 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(gate.asked == 1 && heard.words == ["In progress"])
        let add = { drawn.applied.first { $0.activation == ViewAccessibility.ActionValue(BundlePickerAction.add) } }
        drawn.redraw()
        #expect(add().map { AccessibilityWords($0).value } == "In progress")
        try drawn.activate(named: "Add 2 to cart")
        gate.finish()
        for _ in 0..<20 where add()?.value != nil {
            await Task.yield()
            drawn.redraw()
        }
        #expect(add()?.value == nil, "added: the button is the app's words again")
        #expect(gate.asked == 1, "a second tap while it added did nothing")
        let own = log.sink.entries.filter { $0.category == BundlePickerEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "addTapped count=2")])
    }

    @Test("Its photos' side and the space in its strip come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = BundlePickerMetrics(BundlePickerTokens(), in: theme)
        #expect(standard.imageSide == theme.sizes.ringDiameter(.large))
        #expect(standard.spacing == theme.spacing.xSmall)
        let custom = BundlePickerMetrics(BundlePickerTokens(imageSide: 40, spacing: 2), in: theme)
        #expect(custom.imageSide == (40 * theme.density.scale).rounded())
        #expect(custom.spacing == (2 * theme.density.scale).rounded())
        let merged = BundlePickerTokens(imageSide: 40).overridden(by: BundlePickerTokens(spacing: 2))
        #expect(merged == BundlePickerTokens(imageSide: 40, spacing: 2))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.picker(chosen: HeldValue(["charger"])).frame(width: 360).padding(20),
            width: 400,
            height: 520,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Self.picker(chosen: HeldValue(["charger"])),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
