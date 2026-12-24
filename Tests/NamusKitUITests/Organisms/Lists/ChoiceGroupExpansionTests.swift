import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A choice group whose chosen row opens the app's content under itself, such as the apps to pay from or a card's
/// security code: under the chosen row alone, closing as another is chosen, read as expanded, taking VoiceOver into it
/// after a person's choice, and written by the row's place.
@MainActor
struct ChoiceGroupExpansionTests {
    typealias Method = ChoiceGroupTests.Method
    /// Bank app opens red and the card nothing; cash, which can't be chosen, would open blue.
    static let opened = ["bank": ComponentDirection.red, "cash": ComponentDirection.blue]

    static func group(selection: Binding<String?>, opened: [String: SRGBColor] = opened) -> some View {
        ChoiceGroup(String("Pay with"), options: ChoiceGroupTests.methods, selection: selection) { method in
            Text(verbatim: method.id)
        } disabledReason: { method in
            ChoiceGroupTests.reason(method)
        }
        .expandedContent { method in
            opened[method.id].map { ComponentDirection.probe($0) }
        }
        .frame(width: 280)
    }

    /// `view` drawn in the solid theme, left to right.
    static func drawn(_ view: some View) throws -> Pixels {
        try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
    }

    /// The first and last columns with pixels that show `colour`.
    static func columns(of colour: SRGBColor, in pixels: Pixels) throws -> ClosedRange<Int> {
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { pixels.shows(colour, column: column, row: $0) }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        return first...last
    }

    @Test("Only the chosen row opens: not a chosen row with nothing to open, one that can't be chosen, nor the others")
    func opensUnderTheChosenRow() throws {
        let red = ComponentDirection.red
        #expect(try Self.drawn(Self.group(selection: .constant("bank"))).centreColumn(of: red) != nil)
        #expect(try Self.drawn(Self.group(selection: .constant("card"))).centreColumn(of: red) == nil, "chosen, none")
        #expect(try Self.drawn(Self.group(selection: .constant(nil))).centreColumn(of: red) == nil, "none chosen")
        let cash = try Self.drawn(Self.group(selection: .constant("cash")))
        #expect(cash.centreColumn(of: ComponentDirection.blue) == nil, "the app chose a row it gives a reason for")
    }

    @Test("The content follows the choice: it closes under one row as another row with content is chosen")
    func followsTheChoice() throws {
        let both = ["bank": ComponentDirection.red, "card": ComponentDirection.blue]
        let bankApp = try Self.drawn(Self.group(selection: .constant("bank"), opened: both))
        #expect(bankApp.centreColumn(of: ComponentDirection.red) != nil)
        #expect(bankApp.centreColumn(of: ComponentDirection.blue) == nil)
        let card = try Self.drawn(Self.group(selection: .constant("card"), opened: both))
        #expect(card.centreColumn(of: ComponentDirection.red) == nil)
        #expect(card.centreColumn(of: ComponentDirection.blue) != nil)
    }

    @Test(
        "The content opens under its row, lined up with the row's content past its mark, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func underItsRow(family: Theme.Family, direction: LayoutDirection) throws {
        let group = ChoiceGroup(String("Pay with"), options: [Method(id: "bank")], selection: .constant("bank")) { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .expandedContent { _ in
            ComponentDirection.probe(ComponentDirection.red)
        }
        .frame(width: 280)
        let pixels = try ComponentDirection.draw(group, in: family, direction: direction)
        let row = try #require(pixels.rows(showing: ComponentDirection.blue).last)
        let content = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(content > row, "\(family), \(direction): under the row")
        let rowColumns = try Self.columns(of: ComponentDirection.blue, in: pixels)
        let contentColumns = try Self.columns(of: ComponentDirection.red, in: pixels)
        let isLeftToRight = direction == .leftToRight
        let rowLeading = isLeftToRight ? rowColumns.lowerBound : rowColumns.upperBound
        let contentLeading = isLeftToRight ? contentColumns.lowerBound : contentColumns.upperBound
        #expect(abs(rowLeading - contentLeading) <= 3, "\(family), \(direction): \(rowLeading), \(contentLeading)")
    }

    @Test("With an accessory too, added before or after, the content opens under the row and its accessory")
    func withAccessory() throws {
        let one = [Method(id: "bank")]
        func expectUnder(_ group: some View) throws {
            let pixels = try Self.drawn(group.frame(width: 280))
            let accessory = try #require(pixels.rows(showing: ComponentDirection.blue).last)
            let content = try #require(pixels.rows(showing: ComponentDirection.red).first)
            #expect(content > accessory)
        }
        try expectUnder(
            ChoiceGroup(String("Pay with"), options: one, selection: .constant("bank")) { _ in Text(verbatim: "Bank") }
                .rowAccessory { _ in ComponentDirection.probe(ComponentDirection.blue) }
                .expandedContent { _ in ComponentDirection.probe(ComponentDirection.red) }
        )
        try expectUnder(
            ChoiceGroup(String("Pay with"), options: one, selection: .constant("bank")) { _ in Text(verbatim: "Bank") }
                .expandedContent { _ in ComponentDirection.probe(ComponentDirection.red) }
                .rowAccessory { _ in ComponentDirection.probe(ComponentDirection.blue) }
        )
    }

    @Test("VoiceOver reads the chosen row with content as expanded, and the content as a group of its own")
    func reading() {
        let expanded = ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true, isExpanded: true)
        #expect(AccessibilityWords(expanded).value == "Expanded")
        #expect(expanded.traits == .isSelected)
        #expect(expanded.activation == ViewAccessibility.ActionValue(0), "still chosen by activation")
        let plain = ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true)
        #expect(AccessibilityWords(plain).value == nil, "a row with nothing open reads as before")
        let bankApp = AppliedAccessibilityReading.values(in: Self.group(selection: .constant("bank")))
        #expect(bankApp.contains(expanded))
        #expect(bankApp.contains(ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: true)))
        #expect(bankApp.filter { $0 == DisclosureRowLook.contentAccessibility }.count == 1, "one group, under Bank app")
        let card = AppliedAccessibilityReading.values(in: Self.group(selection: .constant("card")))
        #expect(card.contains(ChoiceRowLook.accessibility(isSelected: true, index: 1, isTakingTaps: true)))
        #expect(!card.contains(DisclosureRowLook.contentAccessibility))
    }

    @Test("A person's choice of a row with content moves VoiceOver into what opens; no other tap does")
    func choosingOpens() {
        let log = ComponentLog()
        let events = ChoiceGroupEvents(log: log.log)
        let options = ChoiceGroupTests.options()
        let chosen = HeldValue<String?>(nil)
        let one = OptionSelection.single(chosen.binding)
        func choose(_ id: String, at index: Int, opens: Bool) -> String? {
            let outcome = ChoiceGroupLook.choose(id, at: index, selection: one, options: options, events: events)
            return ChoiceGroupLook.reading(id, after: outcome, opens: opens, selection: one)
        }
        #expect(choose("bank", at: 0, opens: true) == "bank", "VoiceOver moves into Bank app's content")
        #expect(chosen.value == "bank")
        #expect(choose("bank", at: 0, opens: true) == nil, "already chosen: nothing new opens")
        #expect(choose("card", at: 1, opens: false) == nil, "nothing to open")
        #expect(chosen.value == "card")
        #expect(choose("cash", at: 2, opens: true) == nil, "it can't be chosen")
        #expect(chosen.value == "card")
        let several = HeldValue<Set<String>>(["bank"])
        let many = OptionSelection.multiple(several.binding, limit: nil)
        let outcome = ChoiceGroupLook.choose("bank", at: 0, selection: many, options: options, events: events)
        #expect(ChoiceGroupLook.reading("bank", after: outcome, opens: true, selection: many) == nil, "a row cleared")
        #expect(several.value.isEmpty)
        #expect(log.written == [
            Written(.info, "chosen index=0"),
            Written(.info, "chosen index=1"),
            Written(.info, "cleared index=0")
        ])
    }

    /// A choice was made inside the theme's animation, so every view of the app's that read the selection moved with
    /// it, such as a Pay button's words, and so did every choice of a row with nothing to open.
    @Test("The rows move only as what's open under them changes: a choice between rows with nothing to open moves none")
    func movesOnlyAsContentOpens() {
        let opens = ["bank"]
        func open(_ chosen: Set<String>) -> [String] {
            ChoiceGroupLook.openRows(ChoiceGroupTests.methods, chosen: chosen) { method in
                method.reason == nil && opens.contains(method.id)
            }
        }
        #expect(open([]) == [])
        #expect(open(["bank"]) == ["bank"], "Bank app's content opens: the rows move")
        #expect(open(["card"]) == open([]), "card has nothing to open: from none chosen, nothing moves")
        #expect(open(["cash"]) == [], "cash can't be chosen, so it opens nothing")
        #expect(open(["card", "bank"]) == ["bank"], "in the options' order, the open ones alone")
    }

    /// A group whose selection its own state keeps, as an app's screen does.
    private struct Screen: View {
        @State private var chosen: String?

        var body: some View {
            ChoiceGroupExpansionTests.group(selection: $chosen)
        }
    }

    @Test("Activating a row with content, as VoiceOver's double tap does, chooses it and opens what it holds")
    func activation() async throws {
        let drawn = DrawnAccessibility(Screen())
        #expect(!drawn.applied.contains(DisclosureRowLook.contentAccessibility))
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(0) }
        for _ in 0..<20 where !drawn.applied.contains(DisclosureRowLook.contentAccessibility) {
            await Task.yield()
            drawn.redraw()
        }
        #expect(drawn.applied.contains(DisclosureRowLook.contentAccessibility))
        #expect(drawn.applied.contains(
            ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true, isExpanded: true)
        ))
    }

    @Test("Content opening is written at debug by its row's place as it shows; nothing for a row with nothing to open")
    func written() {
        let direct = ComponentLog()
        ChoiceGroupEvents(log: direct.log).expanded(index: 2)
        #expect(direct.written == [Written(.debug, "expanded index=2")])
        #expect(Written.hasEntryShape("expanded index=2"))
        let bankApp = ComponentLog()
        _ = Stage(Self.group(selection: .constant("bank")).log(bankApp.log))
        #expect(bankApp.written.filter { $0.message.hasPrefix("expanded") } == [Written(.debug, "expanded index=0")])
        let card = ComponentLog()
        _ = Stage(Self.group(selection: .constant("card")).log(card.log))
        #expect(!card.written.contains { $0.message.hasPrefix("expanded") })
    }

    @Test(
        "The content's words in each script show whole under the chosen row, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ChoiceGroup(Text(verbatim: "Pay"), options: [Method(id: "bank")], selection: .constant("bank")) { _ in
                Text(verbatim: "Bank app")
            }
            .expandedContent { _ in title }
        }
    }
}
