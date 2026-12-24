import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The app's removal of an add-on, as the cart row tests stand in for one: it notes each add-on it's asked to remove,
/// then waits until the test lets it finish.
@MainActor
final class AddOnRemovals {
    /// The add-ons asked for, first first.
    private(set) var asked: [CartLine.AddOn.ID] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// The removal itself: what a row runs as the app's `onRemoveAddOn`.
    func remove(_ id: CartLine.AddOn.ID) async {
        asked.append(id)
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
        }
    }

    /// Lets every removal waiting finish.
    func finish() {
        let resumed = waiting
        waiting = []
        for continuation in resumed {
            continuation.resume()
        }
    }
}

/// The extras attached to a line, such as installation: indented rows under the line, each saying what it is and what
/// it costs; in the cart, where the app removes them, each with a "Remove" of its own that waits while the app works.
/// The kit attaches none: an extra the person didn't attach never shows.
extension CartRowTests {
    /// The detailed line with installation and a warranty attached, and gift wrap that isn't.
    static var withAddOns: CartLine {
        var line = detailed
        line.addOns = [
            CartLine.AddOn(
                id: "install",
                title: Text(verbatim: "Installation"),
                price: Price(amount: 499, currencyCode: "INR"),
                isAttached: true
            ),
            CartLine.AddOn(
                id: "wrap",
                title: Text(verbatim: "Gift wrap"),
                price: Price(amount: 49, currencyCode: "INR")
            ),
            CartLine.AddOn(
                id: "warranty",
                title: Text(verbatim: "Extended warranty"),
                price: Price(amount: 999, currencyCode: "INR"),
                isAttached: true
            )
        ]
        return line
    }

    /// `line` with its first add-on's title in `words`, attached or not.
    static func addOnSaying(_ words: Text, isAttached: Bool = true) -> CartLine {
        var line = withAddOns
        line.addOns[0].title = words
        line.addOns[0].isAttached = isAttached
        return line
    }

    /// `line` in the cart, where `removals` removes its add-ons, as wide as a phone's row.
    static func removing(_ line: CartLine, through removals: AddOnRemovals) -> some View {
        CartRow(line, quantity: .constant(1), onRemoveAddOn: { await removals.remove($0) }, onRemove: {})
            .frame(width: 360)
    }

    // MARK: - Add-ons (X50)

    @Test("Each attached add-on reads as one element, its title then its price, and an unattached one never shows")
    func addOnsRead() throws {
        let values = AppliedAccessibilityReading.values(in: Self.removing(Self.withAddOns, through: AddOnRemovals()))
        let addOns = values.filter { $0.element == .ignoringParts && $0.value != nil && $0.activation == nil }
            .map(AccessibilityWords.init)
            .filter { ["Installation", "Extended warranty", "Gift wrap"].contains($0.label) }
        #expect(addOns.map(\.label) == ["Installation", "Extended warranty"], "in the app's order, attached alone")
        let price = try #require(addOns.first?.value)
        #expect(price.contains("499") && price.contains("rupees"), "\(price)")
    }

    @Test("In the cart, each attached add-on has a Remove of its own, named by the add-on, that Voice Control knows")
    func addOnRemoveButtons() throws {
        let values = AppliedAccessibilityReading.values(in: Self.removing(Self.withAddOns, through: AddOnRemovals()))
        let removes = values.filter { $0.activation != nil }.map(AccessibilityWords.init)
            .filter { $0.label?.hasPrefix("Remove ") == true }
        #expect(removes.map(\.label) == ["Remove Installation", "Remove Extended warranty"])
        #expect(removes.first?.inputLabels == ["Remove Installation", "Remove"], "its name, and the word it shows")
        #expect(removes.allSatisfy { $0.value == nil }, "nothing in progress")
        let plain = AppliedAccessibilityReading.values(
            in: CartRow(Self.withAddOns, quantity: .constant(1)) {}.frame(width: 360)
        )
        #expect(values.filter(\.isControl).count == plain.filter(\.isControl).count + 2, "two more buttons")
    }

    @Test("Without the app's removal, saved or on a line of an order, add-ons only say what they are, among the words")
    func addOnsReadOnly() throws {
        let plain = AppliedAccessibilityReading.values(in: Self.inCart(Self.detailed))
        let attached = AppliedAccessibilityReading.values(in: Self.inCart(Self.withAddOns))
        #expect(attached.filter(\.isControl).count == plain.filter(\.isControl).count, "no Remove without the app's")
        #expect(attached.filter { $0 == CartRowLook.wordsAccessibility }.count == 1, "the words, one element")
        #expect(try Self.formsDrawingRed(Self.addOnSaying(Self.red)) == [true, true, true])
        #expect(try Self.drawsRed(Self.inSummary(Self.addOnSaying(Self.red))))
        let summary = AppliedAccessibilityReading.values(in: Self.inSummary(Self.withAddOns))
        #expect(!summary.contains { $0.isControl }, "a line of an order stays one element of words")
    }

    @Test("An add-on the person didn't attach never shows, in any form")
    func unattachedNeverShows() throws {
        let line = Self.addOnSaying(Self.red, isAttached: false)
        #expect(try Self.formsDrawingRed(line) == [false, false, false])
        #expect(try !Self.drawsRed(Self.removing(line, through: AddOnRemovals())))
        #expect(try !Self.drawsRed(Self.inSummary(line)))
    }

    @Test(
        "An add-on shows under the line's words, indented from its leading edge, in either direction",
        arguments: ComponentDirection.directions
    )
    func addOnIndented(direction: LayoutDirection) throws {
        var line = Self.addOnSaying(Self.red)
        line.title = Self.blue
        for family in [Theme.Family.solid, .outlined] {
            for row in [AnyView(Self.removing(line, through: AddOnRemovals())), AnyView(Self.inSummary(line))] {
                let pixels = try ComponentDirection.draw(row, in: family, direction: direction)
                let title = try #require(Self.span(of: ComponentDirection.blue, in: pixels))
                let addOn = try #require(Self.span(of: ComponentDirection.red, in: pixels))
                #expect(addOn.rows.lowerBound > title.rows.upperBound, "\(family), \(direction): under the words")
                let indent = direction == .leftToRight
                    ? addOn.columns.lowerBound - title.columns.lowerBound
                    : title.columns.upperBound - addOn.columns.upperBound
                #expect(indent > 8, "\(family), \(direction): indented by \(indent) pixels")
            }
        }
    }

    /// The app's removal is async: before, the row ran it at each tap, and nothing showed that it was under way.
    @Test("Remove asks the app once, waits with In progress said and announced once, and writes the add-on's place")
    func addOnRemoving() async throws {
        let removals = AddOnRemovals()
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            Self.removing(Self.withAddOns, through: removals)
                .log(log.log)
                .environment(\.announcer, Announcer { heard.announce($0) })
        )
        func warranty() -> AccessibilityWords? {
            drawn.applied.filter { $0.activation != nil }.map(AccessibilityWords.init)
                .first { $0.label == "Remove Extended warranty" }
        }
        try drawn.activate(named: "Remove Extended warranty")
        for _ in 0..<20 where removals.asked.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        drawn.redraw()
        #expect(removals.asked == ["warranty"])
        #expect(warranty()?.value == "In progress")
        #expect(heard.words == ["In progress"], "announced once")
        try drawn.activate(named: "Remove Extended warranty")
        for _ in 0..<5 {
            await Task.yield()
        }
        #expect(removals.asked == ["warranty"], "a second tap while the app works asks nothing")
        removals.finish()
        for _ in 0..<20 where warranty()?.value != nil {
            await Task.yield()
            drawn.redraw()
        }
        #expect(warranty()?.value == nil, "it waits no more once the app is done")
        let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "addOnRemoved index=2 item=<redacted>")], "its place among the line's add-ons")
        #expect(!log.written.contains { entry in
            ["warranty", "Extended", "999", "line-1"].contains { entry.message.contains($0) }
        })
    }

    @Test("Removing an add-on that isn't attached, or is already being removed, asks nothing and writes nothing")
    func addOnRemoveIgnored() {
        let log = ComponentLog()
        let events = CartRowEvents(log: log.log)
        let addOns = Self.withAddOns.addOns
        #expect(!CartRowLook.removeAddOn("wrap", in: addOns, lineID: "line-1", removing: [], events: events))
        #expect(!CartRowLook.removeAddOn("gone", in: addOns, lineID: "line-1", removing: [], events: events))
        let again = CartRowLook.removeAddOn(
            "install",
            in: addOns,
            lineID: "line-1",
            removing: ["install"],
            events: events
        )
        #expect(!again)
        #expect(log.written.isEmpty)
        let another = CartRowLook.removeAddOn(
            "install",
            in: addOns,
            lineID: "line-1",
            removing: ["warranty"],
            events: events
        )
        #expect(another)
        #expect(log.written == [Written(.info, "addOnRemoved index=0 item=<redacted>")])
    }

    @Test(
        "An add-on's title, in Hindi, Tamil and Telugu, shows whole at every text size on a narrow phone",
        arguments: ScriptSample.all
    )
    func addOnScripts(sample: ScriptSample) throws {
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
                CartRow(Self.addOnSaying(title), quantity: .constant(1), onRemoveAddOn: { _ in }, onRemove: {})
            }
        }
    }

    @Test(
        "With add-ons, in the cart and on a line of an order, the rows draw whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func addOnsDraw(family: Theme.Family, direction: LayoutDirection) throws {
        let rows = VStack(spacing: 8) {
            CartRow(Self.withAddOns, quantity: .constant(1), onRemoveAddOn: { _ in }, onRemove: {})
            CartRow(Self.withAddOns, quantity: 1)
        }
        .padding(20)
        try ComponentDirection.expectDraws(rows, width: 400, height: 720, family: family, direction: direction)
    }

    /// The rows and columns `colour` is drawn in, at two pixels a point; nil where it isn't drawn.
    static func span(of colour: SRGBColor, in pixels: Pixels) -> (rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        let rows = pixels.rows(showing: colour)
        let columns = rows.flatMap { pixels.columns(in: $0, drawnIn: colour) }
        guard let top = rows.min(), let bottom = rows.max(), let left = columns.min(), let right = columns.max() else {
            return nil
        }
        return (top...bottom, left...right)
    }
}
