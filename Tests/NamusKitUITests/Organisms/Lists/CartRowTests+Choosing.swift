import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Choosing the lines of an order, such as to return them or to cancel them.
extension CartRowTests {
    /// Why the shirt can't be returned, in the app's words.
    static let closed = Text(verbatim: "Return window closed on 3 Dec")

    @Test("Choosing is written at info, with whether it's chosen now and the line redacted, then sets it")
    func choose() {
        let log = ComponentLog()
        let isSelected = HeldValue(false)
        let events = CartRowEvents(log: log.log)
        CartRowLook.choose(true, id: "line-1", events: events, isSelected: isSelected.binding)
        #expect(isSelected.value)
        CartRowLook.choose(false, id: "line-1", events: events, isSelected: isSelected.binding)
        #expect(!isSelected.value)
        #expect(log.written == [
            Written(.info, "chosen isOn=true item=<redacted>"),
            Written(.info, "chosen isOn=false item=<redacted>")
        ])
        #expect(!log.written.contains { $0.message.contains("line-1") })
    }

    @Test("Choosing, VoiceOver reads the row as one button, selected while chosen, and activating it chooses it")
    func drawnChoosing() throws {
        let log = ComponentLog()
        let isSelected = HeldValue(false)
        let drawn = DrawnAccessibility(
            CartRow(choosing: Self.shirt, isSelected: isSelected.binding).frame(width: 360).log(log.log)
        )
        let unticked = SelectableRowLook.accessibility(isSelecting: true, isSelected: false)
        #expect(drawn.applied.contains(unticked))
        try drawn.activate { $0 == unticked }
        #expect(isSelected.value)
        let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map { Written($0) }
        #expect(own == [Written(.info, "chosen isOn=true item=<redacted>")], "nothing about buying it")
        let ticked = AppliedAccessibilityReading.values(
            in: CartRow(choosing: Self.shirt, isSelected: .constant(true)).frame(width: 360)
        )
        #expect(ticked.contains(SelectableRowLook.accessibility(isSelecting: true, isSelected: true)))
    }

    @Test("Choosing, the row has no stepper, no buttons, no stock and no price change, and writes nothing as it shows")
    func choosingShowsNothingToBuy() {
        let log = ComponentLog()
        var line = Self.soldOut
        line.previousPrice = Price(amount: 599, currencyCode: "INR")
        let row = CartRow(choosing: line, isSelected: .constant(false)).frame(width: 360)
        let values = AppliedAccessibilityReading.values(in: row)
        #expect(!values.contains { $0.adjustment != nil }, "no stepper")
        #expect(!values.contains(ButtonChromeLook.labelAccessibility), "no buttons")
        let words = values.compactMap { AccessibilityWords($0).label }
        #expect(!words.contains { $0.hasPrefix("Price dropped") }, "\(words)")
        _ = Stage(row.log(log.log))
        #expect(!log.sink.entries.contains { $0.category == CartRowEvents.category }, "neither sold out nor cheaper")
    }

    @Test("A line that can't be chosen says why, has no checkbox, and nothing activates it")
    func cannotBeChosen() throws {
        let isSelected = HeldValue(false)
        let drawn = DrawnAccessibility(
            CartRow(choosing: Self.shirt, isSelected: isSelected.binding, reason: Self.closed).frame(width: 360)
        )
        #expect(!drawn.applied.contains { $0.activation != nil }, "nothing to activate")
        #expect(drawn.applied.contains(CartRowLook.wordsAccessibility), "its words, with the reason, one element")
        #expect(throws: DrawnAccessibility.Missing.self) { try drawn.activate() }
        #expect(!isSelected.value)
        func height(_ reason: Text?) throws -> Int {
            let row = CartRow(choosing: Self.shirt, isSelected: .constant(false), reason: reason)
                .frame(width: 360)
                .theme(.solid)
            return try #require(OffscreenDrawing.image(of: row)).height
        }
        #expect(try height(Self.closed) > height(nil), "the reason shows")
    }

    @Test(
        "Choosing, it draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func choosingDirections(family: Theme.Family, direction: LayoutDirection) throws {
        // Padded, as the cart's own, so an elevated card's shadow stays inside the frame.
        let rows = VStack(spacing: 8) {
            CartRow(choosing: Self.shirt, isSelected: .constant(true))
            CartRow(choosing: Self.shirt, isSelected: .constant(false), reason: Self.closed)
        }
        .frame(width: 360)
        .padding(20)
        try ComponentDirection.expectDraws(rows, width: 400, height: 460, family: family, direction: direction)
    }

    @Test("Choosing, at the largest text size it fits a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func choosingLargest(textSize: DynamicTypeSize) throws {
        let rows = VStack(spacing: 8) {
            CartRow(choosing: Self.shirt, isSelected: .constant(true))
            CartRow(choosing: Self.shirt, isSelected: .constant(false), reason: Self.closed)
        }
        try ComponentScripts.expectInside(rows, textSize: textSize, width: ComponentScripts.narrowWidth)
    }
}
