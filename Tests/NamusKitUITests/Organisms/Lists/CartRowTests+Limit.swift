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

    @Test("VoiceOver reads the limit note as the app's words, one element, after the stepper; it adds no control")
    func limitNoteReading() throws {
        let note = Text(verbatim: "Up to 4 per order")
        let values = AppliedAccessibilityReading.values(in: Self.inCart(Self.limited(note: note), quantity: 4))
        let stepper = try #require(values.firstIndex { $0.adjustment != nil })
        let read = try #require(values.firstIndex(of: CartRowLook.limitNoteAccessibility(note)))
        #expect(stepper < read, "after the stepper")
        #expect(AccessibilityWords(values[read]).label == "Up to 4 per order")
        let under = AppliedAccessibilityReading.values(in: Self.inCart(Self.limited(note: note), quantity: 3))
        #expect(!under.contains(CartRowLook.limitNoteAccessibility(note)), "under the limit, nothing to read")
        #expect(values.filter(\.isControl).count == under.filter(\.isControl).count, "no new control")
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
    /// A row that appeared with its note, as a cart scrolls, took VoiceOver from where the person was.
    @Test("VoiceOver moves to the limit note as it comes to show; not as a row appears with it, nor as it goes")
    func limitNoteFocus() {
        let log = ComponentLog()
        let events = CartRowEvents(log: log.log)
        #expect(CartRowLook.limitNoteChanged(wasShown: false, isShown: true, events: events), "it came to show")
        #expect(!CartRowLook.limitNoteChanged(wasShown: true, isShown: true, events: events), "the row appeared")
        #expect(!CartRowLook.limitNoteChanged(wasShown: true, isShown: false, events: events), "it went")
        #expect(!CartRowLook.limitNoteChanged(wasShown: false, isShown: false, events: events))
        #expect(log.written == [Written(.debug, "limitShown"), Written(.debug, "limitShown")], "written where it shows")
    }
}
