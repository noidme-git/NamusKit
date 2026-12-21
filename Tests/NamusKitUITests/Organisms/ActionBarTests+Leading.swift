import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An action bar's leading actions, such as a shop's Store and Chat: icon buttons before the summary and the buttons
/// where the row has room, read first, and one menu of them where it hasn't.
@MainActor
struct ActionBarLeadingTests {
    typealias Written = LogCoverageTests.Written

    static func store(_ perform: @escaping () -> Void = {}) -> BarAction {
        BarAction(String("Store"), systemImage: "storefront", action: perform)
    }

    static func chat(_ perform: @escaping () -> Void = {}) -> BarAction {
        BarAction(String("Chat"), systemImage: "bubble.left", action: perform)
    }

    /// The names VoiceOver hears of the elements the drawn bar names itself.
    static func names(in bar: some View) -> [String] {
        AppliedAccessibilityReading.values(in: bar).compactMap { AccessibilityWords($0).label }
    }

    @Test("Two with symbols show inline, each an icon button named by its title; more, or one without, go in the menu")
    func inlineOrMenu() {
        #expect(ActionBarLook.showsLeadingInline([Self.store(), Self.chat()]))
        #expect(ActionBarLook.showsLeadingInline([Self.store()]))
        #expect(!ActionBarLook.showsLeadingInline([Self.store(), Self.chat(), Self.store()]), "up to two")
        #expect(!ActionBarLook.showsLeadingInline([Self.store(), BarAction(String("Help")) {}]), "a symbol each")
        let roomy = ActionBar(leading: [Self.store(), Self.chat()], primary: BarAction(String("Buy")) {})
        let names = Self.names(in: roomy.frame(width: 390))
        #expect(names.contains("Store") && names.contains("Chat"))
        #expect(!names.contains("More actions"))
        let three = ActionBar(leading: [Self.store(), Self.chat(), Self.store()], primary: BarAction(String("Buy")) {})
        let menu = Self.names(in: three.frame(width: 390))
        #expect(menu.contains("More actions"))
        #expect(!menu.contains("Store"))
    }

    @Test("Where the row has no room for them beside the buttons, the leading actions move into the menu")
    func overflowWhenShort() {
        let bar = ActionBar(
            leading: [Self.store(), Self.chat()],
            primary: BarAction(String("Buy this one now")) {},
            secondary: BarAction(String("Add this one to the cart")) {}
        )
        let narrow = Self.names(in: bar.frame(width: 300))
        #expect(narrow.contains("More actions"))
        #expect(!narrow.contains("Store") && !narrow.contains("Chat"))
    }

    @Test("VoiceOver reads the leading actions first, before the summary, as a group of their own")
    func readFirst() {
        #expect(ActionBarLook.leadingAccessibility.element == .container)
        #expect(ActionBarLook.leadingAccessibility.sortPriority > ActionBarLook.summaryAccessibility.sortPriority)
        let bar = ActionBar(leading: [Self.store()], primary: BarAction(String("Buy")) {}) {
            Text(verbatim: "₹499")
        }
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 390))
        #expect(applied.contains(ActionBarLook.leadingAccessibility))
        #expect(applied.contains(ActionBarLook.summaryAccessibility))
        #expect(AccessibilityWords(ActionBarLook.overflowAccessibility).label == "More actions")
    }

    @Test(
        "Leading actions sit at the leading edge, before the summary, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leadingEdge(family: Theme.Family, direction: LayoutDirection) throws {
        let bar = ActionBar(leading: [Self.store()], primary: BarAction(String("Buy")) {}) {
            ComponentDirection.probe(ComponentDirection.red, squares: 2)
        }
        .frame(width: 390)
        let pixels = try ComponentDirection.draw(bar, in: family, direction: direction)
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.shows(ComponentDirection.red, column: column, row: row) }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        let leadingRoom = direction == .leftToRight ? first : pixels.width - 1 - last
        #expect(leadingRoom >= Int(HitArea.minimumSize), "\(family), \(direction): the icon button comes first")
    }

    @Test("At accessibility sizes the bar keeps two rows: the leading actions with the summary, then the buttons")
    func twoRows() throws {
        let bar = ActionBar(leading: [Self.store()], primary: BarAction(String("Buy")) {}) {
            ComponentDirection.probe(ComponentDirection.red, squares: 2)
        }
        .frame(width: 390)
        let regular = try ComponentDirection.draw(bar, in: .solid, direction: .leftToRight)
        let large = try ComponentDirection.draw(
            bar.dynamicTypeSize(.accessibility3),
            in: .solid,
            direction: .leftToRight
        )
        #expect(large.height > regular.height)
        let summary = try #require(large.rows(showing: ComponentDirection.red).last)
        #expect(summary < large.height / 2, "the summary's row is the first of two")
    }

    @Test("A disabled leading action is dimmed and reads the app's reason as its hint; the reason shows first")
    func disabledReason() {
        let reason = Text(verbatim: "Shop closed")
        let closed = BarAction(String("Chat"), systemImage: "bubble.left", disabledReason: reason) {}
        let bar = ActionBar(leading: [Self.store(), closed], primary: BarAction(String("Buy")) {})
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 390))
        #expect(applied.compactMap { AccessibilityWords($0).hint } == ["Shop closed"])
    }

    /// In the menu a disabled action read as dimmed with no reason anywhere, and its reason showed under the bar with
    /// no action of its own to belong to.
    @Test("In the menu, a disabled action's reason is its item's subtitle, which VoiceOver reads; the bar draws none")
    func reasonInTheMenu() throws {
        let help = BarAction(String("Help"), systemImage: "questionmark.circle") {}
        let reason = ComponentDirection.probe(ComponentDirection.blue)
        let closed = BarAction(String("Chat"), systemImage: "bubble.left", disabledReason: reason) {}
        // Three always fold into the menu.
        let withReason = ActionBar(leading: [Self.store(), closed, help], primary: BarAction(String("Buy")) {})
        let plain = ActionBar(leading: [Self.store(), Self.chat(), help], primary: BarAction(String("Buy")) {})
        let drawn = try ComponentDirection.draw(withReason.frame(width: 390), in: .solid, direction: .leftToRight)
        let without = try ComponentDirection.draw(plain.frame(width: 390), in: .solid, direction: .leftToRight)
        #expect(drawn.rows(showing: ComponentDirection.blue).isEmpty, "no reason under the bar")
        #expect(drawn.height == without.height)
        let items = ActionBarLeadingItems([Self.store(), closed, help]) { _ in }
        let menu = try ComponentDirection.draw(VStack { items }, in: .solid, direction: .leftToRight)
        #expect(!menu.rows(showing: ComponentDirection.blue).isEmpty, "the item shows its reason under its title")
    }

    @Test("Inline, a disabled leading action's reason shows under the bar, from its leading edge")
    func reasonInline() throws {
        let reason = ComponentDirection.probe(ComponentDirection.blue)
        let closed = BarAction(String("Chat"), systemImage: "bubble.left", disabledReason: reason) {}
        let bar = ActionBar(leading: [Self.store(), closed], primary: BarAction(String("Buy")) {}) {
            ComponentDirection.probe(ComponentDirection.red, squares: 2)
        }
        .frame(width: 390)
        #expect(Self.names(in: bar).contains("Chat"), "inline")
        let pixels = try ComponentDirection.draw(bar, in: .solid, direction: .leftToRight)
        let summary = try #require(pixels.rows(showing: ComponentDirection.red).last)
        let shown = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        #expect(shown > summary)
    }

    /// The bar drew its whole row twice, inline and with the menu, so crossing from one to the other made the app's
    /// summary and primary new views, which started over.
    @Test("As the bar narrows and its leading actions fold into the menu, the summary and the app's view stay put")
    func keepsIdentity() {
        let summaryAppeared = HeldValue(0)
        let primaryAppeared = HeldValue(0)
        func bar(width: CGFloat) -> some View {
            ActionBar(leading: [Self.store(), Self.chat()], secondary: BarAction(String("Add to cart")) {}) {
                Color.clear
                    .frame(width: 60, height: 20)
                    .onAppear { primaryAppeared.value += 1 }
            } summary: {
                Text(verbatim: "₹1,299")
                    .onAppear { summaryAppeared.value += 1 }
            }
            .frame(width: width)
        }
        #expect(Self.names(in: bar(width: 600)).contains("Store"), "inline where there's room")
        #expect(Self.names(in: bar(width: 160)).contains("More actions"), "the menu where there isn't")
        summaryAppeared.value = 0
        primaryAppeared.value = 0
        let stage = Stage(bar(width: 600))
        stage.show(bar(width: 160))
        stage.show(bar(width: 600))
        #expect(summaryAppeared.value == 1, "the summary appeared once")
        #expect(primaryAppeared.value == 1, "the app's view appeared once")
    }

    @Test("A choice in the menu writes its place at info, never its title, and runs it; inline, the icon button writes")
    func logs() throws {
        let log = ComponentLog()
        var chats = 0
        ActionBarLook.chooseLeading(Self.chat { chats += 1 }, at: 1, events: ActionBarEvents(log: log.log))
        #expect(chats == 1)
        #expect(log.written == [Written(.info, "overflowChosen index=1")])
        let inline = ComponentLog()
        var stores = 0
        let bar = ActionBar(leading: [Self.store { stores += 1 }], primary: BarAction(String("Buy")) {})
        let drawn = DrawnAccessibility(bar.frame(width: 390).log(inline.log))
        try drawn.activate(named: "Store")
        #expect(stores == 1)
        let categories = Set(inline.sink.entries.map(\.category))
        #expect(categories == [IconButtonEvents.category], "the icon button writes its own tap")
    }

    @Test(
        "Leading actions beside a summary in each script stay inside a narrow bar, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { summary in
            ActionBar(leading: [Self.store(), Self.chat()], primary: BarAction(String(sample.label)) {}) { summary }
        }
    }

    @Test("The gallery shows a bar with a shop's Store and Chat before its buttons")
    func sample() {
        #expect(DisplaySample.allCases.contains(.actionBarLeading))
    }
}
