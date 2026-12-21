import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What a line says besides its name, options and price, where the app gives it: its highlights after its name, who
/// provides it and when it can be delivered under its options, the app's words before its original price, and what the
/// app says of its offers under the price. Each is drawn among the row's words, from the leading edge, so VoiceOver
/// reads it in the order drawn; among an order's lines, the delivery and the offers stay out, with the rest of buying.
extension CartRowTests {
    /// A part of what a line says that the app gives, drawn only where it does.
    enum Said: String, CaseIterable, Sendable {
        case highlights
        case provider
        case delivery
        case originalCaption
        case offersNote
    }

    /// The shirt in stock at the price it was added at, saying everything a line can, each in plain words.
    static var detailed: CartLine {
        var line = shirt
        line.stock = .inStock
        line.previousPrice = nil
        line.highlights = [Highlight(Text(verbatim: "Quality checked"), systemImage: "checkmark.seal")]
        line.provider = Text(verbatim: "Sold by Seller A")
        line.delivery = DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery"))
        line.originalCaption = Text(verbatim: "MRP")
        line.offersNote = Text(verbatim: "2 offers applied")
        return line
    }

    /// `line`, with `part` saying `words` in place of what it said.
    static func saying(_ words: Text, as part: Said, in line: CartLine = detailed) -> CartLine {
        var line = line
        switch part {
        case .highlights: line.highlights = [Highlight(words)]
        case .provider: line.provider = words
        case .delivery: line.delivery = DeliveryEstimate(isDeliverable: true, title: words)
        case .originalCaption: line.originalCaption = words
        case .offersNote: line.offersNote = words
        }
        return line
    }

    /// Solid red squares, where a part shows the app's words.
    static var red: Text {
        ComponentDirection.probe(ComponentDirection.red)
    }

    /// Solid blue squares, one more than the red ones, so the two never line up at an edge and in the middle at once.
    static var blue: Text {
        ComponentDirection.probe(ComponentDirection.blue, squares: 4)
    }

    /// `line` in the cart, with the app's Save for later and Remove, as wide as a phone's row.
    static func inCart(_ line: CartLine) -> some View {
        CartRow(line, quantity: .constant(1), onSaveForLater: {}, onRemove: {}).frame(width: 360)
    }

    /// Where the red part of `row` sits against its blue part, drawn in `family` in `direction`.
    static func redAgainstBlue(
        in row: some View,
        family: Theme.Family,
        direction: LayoutDirection
    ) throws -> PartPlacement {
        try PartPlacement.of(
            ComponentDirection.red,
            against: ComponentDirection.blue,
            in: try ComponentDirection.draw(row, in: family, direction: direction),
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
    }

    /// Whether `row`, drawn in the solid theme left to right, draws anything in red.
    static func drawsRed(_ row: some View) throws -> Bool {
        let pixels = try ComponentDirection.draw(row, in: .solid, direction: .leftToRight)
        return !pixels.rows(showing: ComponentDirection.red).isEmpty
    }

    /// Whether `line`'s red part is drawn in the cart, saved for later, and among an order's lines, in that order.
    static func formsDrawingRed(_ line: CartLine) throws -> [Bool] {
        [
            try drawsRed(inCart(line)),
            try drawsRed(CartRow(savedForLater: line, onMoveToCart: {}, onRemove: {}).frame(width: 360)),
            try drawsRed(CartRow(choosing: line, isSelected: .constant(false)).frame(width: 360))
        ]
    }

    // MARK: - Its highlights (X49)

    @Test(
        "A line's highlights show under its title and over its options, from the leading edge, in either direction",
        arguments: ComponentDirection.directions
    )
    func highlightsAfterTitle(direction: LayoutDirection) throws {
        var titled = Self.saying(Self.red, as: .highlights)
        titled.title = Self.blue
        var optioned = Self.saying(Self.blue, as: .highlights)
        optioned.details = Self.red
        for family in [Theme.Family.solid, .outlined] {
            let highlights = try Self.redAgainstBlue(in: Self.inCart(titled), family: family, direction: direction)
            #expect(highlights == .below(.leading), "\(family), \(direction): \(highlights)")
            let options = try Self.redAgainstBlue(in: Self.inCart(optioned), family: family, direction: direction)
            #expect(options == .below(.leading), "\(family), \(direction): \(options)")
        }
    }

    @Test(
        "Two short highlights share a line, in the app's order, in either direction",
        arguments: ComponentDirection.directions
    )
    func highlightsFlow(direction: LayoutDirection) throws {
        var line = Self.detailed
        line.highlights = [Highlight(Self.blue), Highlight(Self.red)]
        for family in [Theme.Family.solid, .outlined] {
            let second = try Self.redAgainstBlue(in: Self.inCart(line), family: family, direction: direction)
            #expect(second == .after, "\(family), \(direction): \(second)")
        }
    }

    @Test("A line's highlights show in the cart, saved for later and among an order's lines")
    func highlightsInEveryForm() throws {
        #expect(try Self.formsDrawingRed(Self.saying(Self.red, as: .highlights)) == [true, true, true])
    }

    // MARK: - Who provides it (X43)

    @Test(
        "Who provides the line shows under its options, from the leading edge, in either direction",
        arguments: ComponentDirection.directions
    )
    func providerUnderOptions(direction: LayoutDirection) throws {
        var line = Self.saying(Self.red, as: .provider)
        line.details = Self.blue
        for family in [Theme.Family.solid, .outlined] {
            let provider = try Self.redAgainstBlue(in: Self.inCart(line), family: family, direction: direction)
            #expect(provider == .below(.leading), "\(family), \(direction): \(provider)")
        }
    }

    @Test("Who provides the line shows in the cart, saved for later and among an order's lines")
    func providerInEveryForm() throws {
        #expect(try Self.formsDrawingRed(Self.saying(Self.red, as: .provider)) == [true, true, true])
    }

    // MARK: - When it can be delivered (X48)

    @Test(
        "The delivery shows under who provides the line, from the leading edge, in either direction",
        arguments: ComponentDirection.directions
    )
    func deliveryUnderProvider(direction: LayoutDirection) throws {
        var line = Self.saying(Self.red, as: .delivery)
        line.provider = Self.blue
        for family in [Theme.Family.solid, .outlined] {
            let delivery = try Self.redAgainstBlue(in: Self.inCart(line), family: family, direction: direction)
            #expect(delivery == .below(.leading), "\(family), \(direction): \(delivery)")
        }
    }

    /// A time left to a cut-off would tick in every row of a cart, and the row writes nothing of its own about it.
    @Test("The delivery reads as one element with no time left, and writes only what it shows, never its words")
    func deliveryStaysStill() {
        let log = ComponentLog()
        var line = Self.detailed
        line.delivery = DeliveryEstimate(
            isDeliverable: true,
            title: Text(verbatim: "Free delivery"),
            cutoff: .distantFuture
        )
        _ = Stage(Self.inCart(line).log(log.log))
        func written(under category: String) -> [Written] {
            log.sink.entries.filter { $0.category == category }.map(Written.init)
        }
        #expect(written(under: DeliveryPromiseLineEvents.category) == [
            Written(.debug, "shown options=1 hasCutoff=false")
        ])
        #expect(written(under: CartRowEvents.category).isEmpty, "the row writes nothing of what a line says")
        let said = ["Free delivery", "Seller A", "Quality checked", "MRP", "offers applied", "Cotton", "line-1"]
        #expect(!log.written.contains { entry in said.contains { entry.message.contains($0) } })
        let delivery = AppliedAccessibilityReading.values(in: Self.inCart(line))
            .filter { $0.spokenGivenLabel?.contains("delivery") == true }
        #expect(delivery.map(\.spokenGivenLabel) == ["Free delivery"], "the app's words alone: no time left")
        #expect(delivery.map(\.element) == [.ignoringParts])
    }

    @Test("The delivery shows in the cart and saved for later; among an order's lines, nothing about buying shows")
    func deliveryNotWhileChoosing() throws {
        #expect(try Self.formsDrawingRed(Self.saying(Self.red, as: .delivery)) == [true, true, false])
    }

    // MARK: - The words before its original price (X46)

    @Test("The app's words before the original price show where the price is struck, and not without a struck price")
    func originalCaption() throws {
        var line = Self.saying(Self.red, as: .originalCaption)
        #expect(try Self.formsDrawingRed(line) == [true, true, true], "the price shows in every form")
        line.originalPrice = nil
        #expect(try !Self.drawsRed(Self.inCart(line)), "no struck price for the words to name")
    }

    @Test(
        "The words before the original price sit on the price's line, under the delivery, in either direction",
        arguments: ComponentDirection.directions
    )
    func originalCaptionUnderDelivery(direction: LayoutDirection) throws {
        var line = Self.saying(Self.red, as: .originalCaption)
        line = Self.saying(Self.blue, as: .delivery, in: line)
        for family in [Theme.Family.solid, .outlined] {
            let caption = try Self.redAgainstBlue(in: Self.inCart(line), family: family, direction: direction)
            let isUnder = if case .below = caption { true } else { false }
            #expect(isUnder, "\(family), \(direction): \(caption)")
        }
    }

    // MARK: - What the app says of its offers (X47)

    @Test(
        "The offers note shows under the price, on the leading side, in either direction",
        arguments: ComponentDirection.directions
    )
    func offersUnderPrice(direction: LayoutDirection) throws {
        var line = Self.saying(Self.red, as: .offersNote)
        line = Self.saying(Self.blue, as: .originalCaption, in: line)
        for family in [Theme.Family.solid, .outlined] {
            let note = try Self.redAgainstBlue(in: Self.inCart(line), family: family, direction: direction)
            let isUnder = if case .below = note { true } else { false }
            #expect(isUnder, "\(family), \(direction): \(note)")
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: Self.inCart(line),
                family: family,
                direction: direction
            )
        }
    }

    /// Nothing else on the line is in the success tone: no discount, no drop in price, a highlight in the accent's.
    @Test(
        "The offers note is drawn after a symbol in the success tone, so it shows by more than its words",
        arguments: ComponentDirection.directions
    )
    func offersTone(direction: LayoutDirection) throws {
        let success = Theme.Family.solid.theme.palette(for: .light).success.text
        var plain = Self.detailed
        plain.originalPrice = nil
        plain.offersNote = nil
        let noted = Self.saying(Self.red, as: .offersNote, in: plain)
        let withoutNote = try ComponentDirection.draw(Self.inCart(plain), in: .solid, direction: direction)
        #expect(withoutNote.rows(showing: success).isEmpty, "nothing else in the success tone")
        let withNote = try ComponentDirection.draw(Self.inCart(noted), in: .solid, direction: direction)
        let symbol = try #require(withNote.centreColumn(of: success), "the symbol draws in the success tone")
        let words = try #require(withNote.centreColumn(of: ComponentDirection.red), "the note's words draw")
        #expect(direction == .leftToRight ? symbol < words : symbol > words, "the symbol comes first")
    }

    @Test("The offers note shows in the cart and saved for later; among an order's lines, nothing about buying shows")
    func offersNotWhileChoosing() throws {
        #expect(try Self.formsDrawingRed(Self.saying(Self.red, as: .offersNote)) == [true, true, false])
    }

    // MARK: - With the options' chip

    /// `line` in the cart with its options in their chip, the first control after the words, then the stepper and
    /// Remove, as wide as a phone's row.
    static func withChip(_ line: CartLine) -> some View {
        CartRow(line, quantity: .constant(1), onChangeVariant: {}, onRemove: {}).frame(width: 360)
    }

    /// The chip is the first control after the words, so a part drawn over it is drawn among them, read as the row's
    /// one element of words before any control. A part drawn under the controls, its own element read after Remove,
    /// would sit under the chip. Where the app lets people change the options, they leave the words for the chip, so
    /// they come after all the line says.
    @Test(
        "With the options' chip, the highlights, provider, delivery, price's caption and offers note show over it",
        arguments: Said.allCases, ComponentDirection.directions
    )
    func linesOverTheChip(part: Said, direction: LayoutDirection) throws {
        var line = Self.saying(Self.blue, as: part)
        line.details = Self.red
        for family in [Theme.Family.solid, .outlined] {
            let chip = try Self.redAgainstBlue(in: Self.withChip(line), family: family, direction: direction)
            let isUnder = if case .below = chip { true } else { false }
            #expect(isUnder, "\(part), \(family), \(direction): \(chip)")
        }
    }

    // MARK: - Everything a line says, together

    /// Every form draws its words through this one view, so their being one element doesn't hang on each form making
    /// them one. Values are read inner views first, so the words' own comes last when it holds every part's.
    @Test("A line's words, drawn on their own, read as one element around every part they draw")
    func wordsOneElement() {
        let words = CartRowWords(
            line: Self.detailed,
            spacing: 4,
            showsDetails: true,
            showsBuying: true,
            quantity: 2,
            addOns: [],
            reason: nil
        )
        let values = AppliedAccessibilityReading.values(in: words)
        #expect(values.filter { $0 == CartRowLook.wordsAccessibility }.count == 1, "one element of words")
        #expect(values.count > 1, "the delivery and the quantity apply their own, inside it")
        #expect(values.last == CartRowLook.wordsAccessibility, "around every part's own")
    }

    @Test("What a line says adds no control and no action to the row, and the words stay one element")
    func linesAddNoControl() {
        func values(_ line: CartLine) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(in: Self.inCart(line))
        }
        var plain = Self.detailed
        plain.highlights = []
        plain.provider = nil
        plain.delivery = nil
        plain.originalCaption = nil
        plain.offersNote = nil
        let detailed = values(Self.detailed)
        #expect(detailed.filter { $0 == CartRowLook.wordsAccessibility }.count == 1, "the words, one element")
        #expect(detailed.filter(\.isControl).count == values(plain).filter(\.isControl).count, "no new control")
        #expect(detailed.flatMap(\.actions).count == values(plain).flatMap(\.actions).count, "no new action")
        #expect(detailed.contains { $0.spokenGivenLabel == "Free delivery" }, "its delivery is drawn")
    }

    @Test(
        "The app's words on each new line, in Hindi, Tamil and Telugu, show whole at every text size on a narrow phone",
        arguments: [Said.highlights, .provider, .delivery, .offersNote], ScriptSample.all
    )
    func linesScripts(part: Said, sample: ScriptSample) throws {
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { words in
                CartRow(Self.saying(words, as: part), quantity: .constant(1)) {}
            }
        }
    }

    @Test(
        "Saying everything, at the largest text size it fits a narrow phone",
        arguments: ScriptRenderingTests.textSizes
    )
    func linesLargest(textSize: DynamicTypeSize) throws {
        let row = CartRow(Self.detailed, quantity: .constant(1), onSaveForLater: {}, onRemove: {})
        try ComponentScripts.expectInside(row, textSize: textSize, width: ComponentScripts.narrowWidth)
    }

    @Test(
        "Saying everything, in the cart and saved for later, it draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func linesDraw(family: Theme.Family, direction: LayoutDirection) throws {
        // Padded, as the cart's own, so an elevated card's shadow stays inside the frame.
        let rows = VStack(spacing: 8) {
            CartRow(Self.detailed, quantity: .constant(1), onSaveForLater: {}, onRemove: {})
            CartRow(savedForLater: Self.detailed, onMoveToCart: {}, onRemove: {})
        }
        .padding(20)
        try ComponentDirection.expectDraws(rows, width: 400, height: 640, family: family, direction: direction)
    }
}
