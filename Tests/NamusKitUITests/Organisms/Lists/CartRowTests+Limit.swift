import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The app's words about the most one order may hold, under a cart line's stepper once the quantity stops at that
/// limit, or the app lowered it there: so a person whose plus stopped working is told why.
extension CartRowTests {
    /// The detailed line, which one order may hold four of, with the app's words about that limit.
    static func limited(note: Text = Text(verbatim: "Up to 4 per order")) -> CartLine {
        var line = detailed
        line.maximumQuantity = 4
        line.limitNote = note
        return line
    }

    /// `line` in the cart, `quantity` of it, as wide as a phone's row.
    static func inCart(_ line: CartLine, quantity: Int) -> some View {
        CartRow(line, quantity: .constant(quantity), onSaveForLater: {}, onRemove: {}).frame(width: 360)
    }

    // MARK: - The limit note (X44)

    @Test("The limit note shows at the line's limit or above it, where the app gives one and the line can be bought")
    func limitNoteShows() {
        let line = Self.limited()
        #expect(CartRowLook.showsLimitNote(line, quantity: 4), "at the limit")
        #expect(CartRowLook.showsLimitNote(line, quantity: 6), "above it, as the app holds it")
        #expect(!CartRowLook.showsLimitNote(line, quantity: 3), "below it")
        var unnoted = line
        unnoted.limitNote = nil
        #expect(!CartRowLook.showsLimitNote(unnoted, quantity: 4), "no words of the app's")
        var fewLeft = line
        fewLeft.stock = .limited(remaining: 2)
        #expect(!CartRowLook.showsLimitNote(fewLeft, quantity: 2), "the stock stops it, and says so itself")
        var soldOut = line
        soldOut.stock = .outOfStock
        #expect(!CartRowLook.showsLimitNote(soldOut, quantity: 4), "nothing to buy, no stepper")
        var none = line
        none.maximumQuantity = 0
        #expect(CartRowLook.showsLimitNote(none, quantity: 1), "a line holds one at least, its limit then")
    }

    @Test("Drawn in the cart, the limit note shows at the limit and not under it; saved, in a summary or chosen, never")
    func limitNoteForms() throws {
        let line = Self.limited(note: Self.red)
        #expect(try Self.drawsRed(Self.inCart(line, quantity: 4)))
        #expect(try !Self.drawsRed(Self.inCart(line, quantity: 3)))
        #expect(try !Self.drawsRed(CartRow(savedForLater: line, onMoveToCart: {}, onRemove: {}).frame(width: 360)))
        #expect(try !Self.drawsRed(Self.inSummary(line, quantity: 4)))
        #expect(try !Self.drawsRed(CartRow(choosing: line, isSelected: .constant(false)).frame(width: 360)))
    }

    @Test(
        "The limit note shows under the line's words and its stepper, from the leading edge, in either direction",
        arguments: ComponentDirection.directions
    )
    func limitNoteUnderStepper(direction: LayoutDirection) throws {
        let line = Self.withIssue(Self.blue, in: Self.limited(note: Self.red))
        for family in [Theme.Family.solid, .outlined] {
            let note = try Self.redAgainstBlue(in: Self.inCart(line, quantity: 4), family: family, direction: direction)
            let isUnder = if case .below = note { true } else { false }
            #expect(isUnder, "\(family), \(direction): \(note)")
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: Self.inCart(line, quantity: 4),
                family: family,
                direction: direction
            )
        }
    }

    /// A note read as an element of its own, after the buttons, took VoiceOver off the stepper mid-adjustment.
    @Test("VoiceOver hears the limit note in the stepper's value, after the number, at the limit or above it only")
    func limitNoteReading() throws {
        let note = Text(verbatim: "Up to 4 per order")
        func values(at quantity: Int) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(in: Self.inCart(Self.limited(note: note), quantity: quantity))
        }
        func stepper(at quantity: Int) throws -> AccessibilityWords {
            AccessibilityWords(try #require(values(at: quantity).first { $0.adjustment != nil }))
        }
        #expect(try stepper(at: 4).label == "Quantity")
        #expect(try stepper(at: 4).value == "4, Up to 4 per order", "at the limit, said with the change")
        #expect(try stepper(at: 6).value == "6, Up to 4 per order", "above it, as the app holds it")
        #expect(try stepper(at: 3).value == "3", "under it, the number alone")
        #expect(!values(at: 4).contains { AccessibilityWords($0).label == "Up to 4 per order" }, "not read again")
        #expect(values(at: 4).filter(\.isControl).count == values(at: 3).filter(\.isControl).count, "no new control")
    }

    @Test("A limit note that shows is written once at debug, and again only when it comes back; never its words")
    func limitShown() {
        let log = ComponentLog()
        let line = Self.limited()
        func row(_ quantity: Int) -> some View {
            CartRow(line, quantity: .constant(quantity)) {}.frame(width: 360).log(log.log)
        }
        var own: [Written] {
            log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        }
        let stage = Stage(row(2))
        stage.show(row(3))
        #expect(own.isEmpty, "under the limit")
        stage.show(row(4))
        stage.show(row(5))
        #expect(own == [Written(.debug, "limitShown")], "once while it shows")
        stage.show(row(3))
        stage.show(row(4))
        #expect(own == [Written(.debug, "limitShown"), Written(.debug, "limitShown")], "again once it came back")
        let shownAtOnce = ComponentLog()
        _ = Stage(CartRow(line, quantity: .constant(4)) {}.frame(width: 360).log(shownAtOnce.log))
        #expect(shownAtOnce.written.filter { $0.message == "limitShown" }.count == 1, "shown as the row appears")
        #expect(!log.written.contains { $0.message.contains("per order") || $0.message.contains("line-1") })
    }

    @Test(
        "A long limit note, in Hindi, Tamil and Telugu, shows whole at every text size on a narrow phone",
        arguments: ScriptSample.all
    )
    func limitNoteScripts(sample: ScriptSample) throws {
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { words in
                CartRow(Self.limited(note: words), quantity: .constant(4)) {}
            }
        }
    }

    @Test(
        "At its limit, with the note, the row draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func limitNoteDraws(family: Theme.Family, direction: LayoutDirection) throws {
        let row = CartRow(Self.limited(), quantity: .constant(4), onSaveForLater: {}, onRemove: {}).padding(20)
        try ComponentDirection.expectDraws(row, width: 400, height: 480, family: family, direction: direction)
    }
}

extension CartRowTests {
    /// The stepper says what the row gives it after the number, and only the number while the app updates it.
    @Test("A stepper's number reads the words it's given after the quantity; In progress alone while the app updates")
    func stepperValueNote() {
        let note = Text(verbatim: "Up to 4 per order")
        let noted = QuantityStepperLook.valueAccessibility(value: 4, canRemove: true, note: note)
        #expect(AccessibilityWords(noted).value == "4, Up to 4 per order")
        #expect(noted.adjustment != nil && AccessibilityWords(noted).label == "Quantity", "still the adjustable number")
        let updating = QuantityStepperLook.valueAccessibility(value: 4, canRemove: true, isUpdating: true, note: note)
        #expect(AccessibilityWords(updating).value == "In progress")
        let plain = QuantityStepperLook.valueAccessibility(value: 4, canRemove: true)
        #expect(AccessibilityWords(plain).value == "4")
    }
}
