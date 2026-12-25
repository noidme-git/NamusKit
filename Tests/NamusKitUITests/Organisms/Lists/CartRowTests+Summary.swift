import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A line of an order in a checkout's or an order's summary: what it is, how many and what it costs, read-only, one
/// element of words; and what stops a line being ordered as it is, last among its words, in every form.
extension CartRowTests {
    /// `line` as a line of an order's summary, `quantity` of it, as wide as a phone's row.
    static func inSummary(_ line: CartLine, quantity: Int = 2) -> some View {
        CartRow(line, quantity: quantity).frame(width: 360)
    }

    /// `line`, with `words` as what stops it being ordered.
    static func withIssue(_ words: Text, in line: CartLine = detailed) -> CartLine {
        var line = line
        line.issue = words
        return line
    }

    /// The detailed line with nothing in the warning tone or the success tone: no price struck, no offers note.
    static var quiet: CartLine {
        var line = detailed
        line.originalPrice = nil
        line.offersNote = nil
        return line
    }

    // MARK: - The summary (X52)

    /// A summary has nothing to act on: a control in it would read as one more stop with nothing to do. The summary
    /// was a second read-only form on the cart's card, read as a group, beside the line of an order.
    @Test("A summary reads as its words, one element, with no group, control, action or adjustment")
    func summaryOneElement() {
        let values = AppliedAccessibilityReading.values(in: Self.inSummary(Self.withIssue(Self.red)))
        #expect(values.filter { $0 == CartRowLook.wordsAccessibility }.count == 1, "the words, one element")
        #expect(!values.contains(CartRowLook.rowAccessibility), "no group: a line of an order, with no card")
        #expect(!values.contains { $0.isControl }, "no stepper, button or checkbox")
        #expect(values.flatMap(\.actions).isEmpty, "no action")
        #expect(!values.contains { $0.adjustment != nil }, "nothing to adjust")
    }

    @Test("A summary says how many in the kit's word Quantity, with the app's number as it is, before the price")
    func summaryQuantity() throws {
        let values = AppliedAccessibilityReading.values(in: Self.inSummary(Self.shirt, quantity: 12))
        let quantity = try #require(
            values.firstIndex(of: CartRowLook.quantityAccessibility(12)),
            "twelve, above the line's limit and its stock: a summary says what the order holds"
        )
        let words = AccessibilityWords(values[quantity])
        #expect(words.label == "Quantity" && words.value == "12", "\(words)")
        let price = try #require(values.firstIndex(of: PriceLabel.accessibility(isAvailable: true)))
        #expect(quantity < price, "read before the price")
    }

    @Test("Only a line of an order given how many says Quantity; in the cart, the stepper says how many")
    func quantityOnlyInSummary() {
        func saysQuantity(_ row: some View) -> Bool {
            AppliedAccessibilityReading.values(in: row).contains { value in
                value.element == .ignoringParts && AccessibilityWords(value).label == "Quantity"
                    && value.adjustment == nil
            }
        }
        #expect(saysQuantity(Self.inSummary(Self.shirt, quantity: 1)))
        #expect(!saysQuantity(Self.inCart(Self.shirt)))
        #expect(!saysQuantity(CartRow(savedForLater: Self.shirt, onMoveToCart: {}, onRemove: {}).frame(width: 360)))
        #expect(!saysQuantity(CartRow(Self.shirt).frame(width: 360)))
    }

    @Test(
        "A summary's title starts at the leading edge, in every theme, in either direction",
        arguments: ComponentDirection.directions
    )
    func summaryRightToLeft(direction: LayoutDirection) throws {
        var line = Self.detailed
        line.title = Self.red
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: Self.inSummary(line),
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "A summary saying everything, with an issue, fits a narrow phone at the largest text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func summaryLargest(textSize: DynamicTypeSize) throws {
        let line = Self.withIssue(Text(verbatim: "Can't be delivered to 560001"))
        try ComponentScripts.expectInside(
            CartRow(line, quantity: 2),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A summary, with an issue and sold out, draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func summaryDraws(family: Theme.Family, direction: LayoutDirection) throws {
        let rows = VStack(spacing: 8) {
            CartRow(Self.withIssue(Text(verbatim: "Can't be delivered to 560001")), quantity: 2)
            CartRow(Self.soldOut, quantity: 1)
        }
        .padding(20)
        try ComponentDirection.expectDraws(rows, width: 400, height: 640, family: family, direction: direction)
    }

    // MARK: - What stops a line being ordered (X52)

    /// A line of an order shows no offers note, so its last part before the issue is an extra attached to it.
    @Test(
        "The issue shows last among the words, in the cart under the offers note, in a summary under the extras",
        arguments: ComponentDirection.directions
    )
    func issueLast(direction: LayoutDirection) throws {
        let inCart = Self.withIssue(Self.red, in: Self.saying(Self.blue, as: .offersNote))
        let ordered = Self.withIssue(Self.red, in: Self.addOnSaying(Self.blue))
        for family in [Theme.Family.solid, .outlined] {
            for row in [AnyView(Self.inCart(inCart)), AnyView(Self.inSummary(ordered))] {
                let issue = try Self.redAgainstBlue(in: row, family: family, direction: direction)
                let isUnder = if case .below = issue { true } else { false }
                #expect(isUnder, "\(family), \(direction): \(issue)")
                try ComponentDirection.expect(
                    ComponentDirection.red,
                    isLeading: true,
                    in: row,
                    family: family,
                    direction: direction
                )
            }
        }
    }

    /// Words alone in the caption's colour would read as any other line; the symbol and the tone say it's a warning.
    @Test(
        "The issue is drawn after a symbol in the warning tone, so it shows by more than its words",
        arguments: ComponentDirection.directions
    )
    func issueTone(direction: LayoutDirection) throws {
        let warning = Theme.Family.solid.theme.palette(for: .light).warning.text
        let plain = try ComponentDirection.draw(Self.inCart(Self.quiet), in: .solid, direction: direction)
        #expect(plain.rows(showing: warning).isEmpty, "nothing else in the warning tone")
        let issued = try ComponentDirection.draw(
            Self.inCart(Self.withIssue(Self.red, in: Self.quiet)),
            in: .solid,
            direction: direction
        )
        let symbol = try #require(issued.centreColumn(of: warning), "the symbol draws in the warning tone")
        let words = try #require(issued.centreColumn(of: ComponentDirection.red), "the issue's words draw")
        #expect(direction == .leftToRight ? symbol < words : symbol > words, "the symbol comes first")
    }

    /// Choosing an order's lines once hid the issue; a line of an order, the summary's form too, shows it.
    @Test("The issue shows in the cart, saved for later and on a line of an order, with or without how many")
    func issueForms() throws {
        let line = Self.withIssue(Self.red)
        #expect(try Self.formsDrawingRed(line) == [true, true, true])
        #expect(try Self.drawsRed(Self.inSummary(line)))
    }

    /// The extras the app removes are controls, after all the words, so the issue, the last of the words, shows over
    /// them; extras shown as words come before it. A test of both pins the one rule.
    @Test(
        "The issue shows over the extras the app removes and under those shown as words, in either direction",
        arguments: ComponentDirection.directions
    )
    func issueAndExtras(direction: LayoutDirection) throws {
        for family in [Theme.Family.solid, .outlined] {
            let removable = Self.withIssue(Self.blue, in: Self.addOnSaying(Self.red))
            let rows = try Self.redAgainstBlue(
                in: Self.removing(removable, through: AddOnRemovals()),
                family: family,
                direction: direction
            )
            let rowsUnder = if case .below = rows { true } else { false }
            #expect(rowsUnder, "the extra's row under the issue: \(family), \(direction): \(rows)")
            let shown = Self.withIssue(Self.red, in: Self.addOnSaying(Self.blue))
            let words = try Self.redAgainstBlue(in: Self.inCart(shown), family: family, direction: direction)
            let issueUnder = if case .below = words { true } else { false }
            #expect(issueUnder, "the issue under the extra's words: \(family), \(direction): \(words)")
        }
    }

    /// The chip is the first control after the words, so an issue drawn over it is drawn among them: one drawn under
    /// the controls, its own element, would sit under the chip.
    @Test("With the options' chip, the issue shows over it, among the words", arguments: ComponentDirection.directions)
    func issueOverTheChip(direction: LayoutDirection) throws {
        var line = Self.withIssue(Self.blue)
        line.details = Self.red
        for family in [Theme.Family.solid, .outlined] {
            let chip = try Self.redAgainstBlue(in: Self.withChip(line), family: family, direction: direction)
            let isUnder = if case .below = chip { true } else { false }
            #expect(isUnder, "\(family), \(direction): \(chip)")
        }
    }

    @Test("The issue adds no control and no action, and the words stay one element")
    func issueAddsNoControl() {
        let plain = AppliedAccessibilityReading.values(in: Self.inCart(Self.detailed))
        let issued = AppliedAccessibilityReading.values(
            in: Self.inCart(Self.withIssue(Text(verbatim: "Can't be delivered to 560001")))
        )
        #expect(issued.filter { $0 == CartRowLook.wordsAccessibility }.count == 1)
        #expect(issued.filter(\.isControl).count == plain.filter(\.isControl).count, "no new control")
        #expect(issued.flatMap(\.actions).count == plain.flatMap(\.actions).count, "no new action")
    }

    @Test("An issue that shows is written once at debug, and again only when it comes back; never its words")
    func issueShown() {
        let log = ComponentLog()
        let issued = Self.withIssue(Text(verbatim: "Can't be delivered to 560001"))
        func row(_ line: CartLine, quantity: Int) -> some View {
            CartRow(line, quantity: .constant(quantity)) {}.frame(width: 360).log(log.log)
        }
        var own: [Written] {
            log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        }
        let stage = Stage(row(issued, quantity: 1))
        stage.show(row(issued, quantity: 2))
        #expect(own == [Written(.debug, "issueShown")], "once while it shows, whatever else changes")
        stage.show(row(Self.detailed, quantity: 2))
        stage.show(row(issued, quantity: 2))
        #expect(own == [Written(.debug, "issueShown"), Written(.debug, "issueShown")], "again once it came back")
        #expect(!log.written.contains { $0.message.contains("560001") || $0.message.contains("line-1") })
    }

    @Test("A line of an order writes its issue as the cart does, and nothing about buying it, sold out though it is")
    func issueShownByForm() {
        let issued = Self.withIssue(Text(verbatim: "Can't be delivered to 560001"), in: Self.soldOut)
        for row in [AnyView(Self.inSummary(issued)), AnyView(CartRow(issued).frame(width: 360))] {
            let log = ComponentLog()
            _ = Stage(row.log(log.log))
            let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
            #expect(own == [Written(.debug, "issueShown")], "no stock warning: a line of an order shows none")
        }
    }

    /// A line of an order has no card's padding, so the marks under its last line, the issue, drew past its frame.
    @Test(
        "The issue's words, in Hindi, Tamil and Telugu, show whole at every text size on a narrow phone",
        arguments: ScriptSample.all
    )
    func issueScripts(sample: ScriptSample) throws {
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { words in
                CartRow(Self.withIssue(words), quantity: 2)
            }
        }
    }

    /// The marks over its first line, the title, drew past the top of its frame, as the issue's did at the bottom.
    @Test(
        "A line of an order's title, in Hindi, Tamil and Telugu, shows whole at every text size on a narrow phone",
        arguments: ScriptSample.all
    )
    func orderedTitleScripts(sample: ScriptSample) throws {
        for textSize in ScriptRenderingTests.textSizes {
            // Two lines at the default size, by design, as ``CartRowTests/scripts(sample:textSize:)`` draws them.
            let title = textSize.isAccessibilitySize ? sample.title : sample.label
            try ComponentScripts.checkNarrowTitle(title, textSize: textSize) { words in
                var line = Self.shirt
                line.title = words
                return CartRow(line)
            }
        }
    }
}
