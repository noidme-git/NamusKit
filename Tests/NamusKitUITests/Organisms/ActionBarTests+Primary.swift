import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// An action bar whose primary is the app's own view, such as a system payment button: the bar gives it the room and
/// the height of its own buttons, and never restyles it.
@MainActor
struct ActionBarPrimaryViewTests {
    /// The app's view: a block of one colour, which shows whether the bar tints, dims or reshapes it.
    static var probe: some View {
        Color(ComponentDirection.red)
    }

    @Test("The app's primary is as tall as the bar's own buttons, inside its padding, in every theme")
    func height() throws {
        for family in Theme.Family.allCases {
            let hosted = try ComponentDirection.draw(
                ActionBar { Self.probe }.frame(width: 390),
                in: family,
                direction: .leftToRight
            )
            let own = try ComponentDirection.draw(
                ActionBar(primary: BarAction(String("Pay")) {}).frame(width: 390),
                in: family,
                direction: .leftToRight
            )
            #expect(hosted.height == own.height, "\(family): the bar keeps its height")
            let rows = hosted.rows(showing: ComponentDirection.red)
            let top = try #require(rows.first)
            let bottom = try #require(rows.last)
            #expect(rows.count == bottom - top + 1, "\(family): one block")
            #expect(top > 0 && top == hosted.height - 1 - bottom, "\(family): inside the bar's padding")
        }
    }

    @Test("Without a summary it takes the bar's width inside its padding, and keeps its own colour: never restyled")
    func room() throws {
        let pixels = try ComponentDirection.draw(
            ActionBar { Self.probe }.frame(width: 390),
            in: .glass,
            direction: .leftToRight
        )
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.shows(ComponentDirection.red, column: column, row: row) }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        #expect(first > 0 && first == pixels.width - 1 - last)
        let row = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(pixels.shows(ComponentDirection.red, column: (first + last) / 2, row: row))
    }

    @Test(
        "With a summary, the summary leads and the app's primary trails, in every direction",
        arguments: ComponentDirection.directions
    )
    func trails(direction: LayoutDirection) throws {
        let bar = ActionBar {
            Color(ComponentDirection.blue)
        } summary: {
            ComponentDirection.probe(ComponentDirection.red, squares: 2)
        }
        .frame(width: 390)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: bar,
            family: .solid,
            direction: direction
        )
    }

    /// The least width of a system payment button that shows its words, as Apple's guidelines size one.
    static let systemButtonWidth: CGFloat = 140

    /// The app's view sat in an overlay of a hidden space as flexible as the summary, so beside a summary it got half
    /// what was left after the secondary, and the leading actions stayed inline beside it.
    @Test("Beside a summary, a secondary and two leading actions it keeps its own least width; the leading ones fold")
    func keepsItsWidth() throws {
        let bar = ActionBar(
            leading: [ActionBarLeadingTests.store(), ActionBarLeadingTests.chat()],
            secondary: BarAction(String("Add to Cart")) {}
        ) {
            Self.probe.frame(minWidth: Self.systemButtonWidth)
        } summary: {
            Text(verbatim: "₹1,299")
        }
        .frame(width: 390)
        let pixels = try ComponentDirection.draw(bar, in: .solid, direction: .leftToRight)
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.shows(ComponentDirection.red, column: column, row: row) }
        }
        // Two pixels a point.
        #expect(columns.count >= Int(Self.systemButtonWidth) * 2, "the app's view keeps its least width")
        let names = ActionBarLeadingTests.names(in: bar)
        #expect(names.contains("More Actions"), "the leading actions make room in their menu")
        #expect(!names.contains("Store") && !names.contains("Chat"))
    }

    @Test("With room, the app's view keeps the width it asks for and the summary takes the rest, as the bar's own does")
    func idealWidth() throws {
        let bar = ActionBar {
            Self.probe.frame(idealWidth: Self.systemButtonWidth)
        } summary: {
            Text(verbatim: "₹1,299")
        }
        .frame(width: 390)
        let pixels = try ComponentDirection.draw(bar, in: .solid, direction: .leftToRight)
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.shows(ComponentDirection.red, column: column, row: row) }
        }
        // Two pixels a point, give or take one at each edge.
        let own = Int(Self.systemButtonWidth) * 2
        #expect((own - 2)...(own + 2) ~= columns.count, "its own width, not half the row: \(columns.count)")
    }

    @Test("VoiceOver reads the app's view as it reads itself: the bar adds nothing to it but the group around it")
    func reading() {
        let applied = AppliedAccessibilityReading.values(in: ActionBar { Self.probe }.frame(width: 390))
        #expect(applied == [ActionBarLook.accessibility])
        let withSecondary = ActionBar(secondary: BarAction(String("Save")) {}) { Self.probe }
        let both = AppliedAccessibilityReading.values(in: withSecondary.frame(width: 390))
        #expect(both.contains(ButtonChromeLook.labelAccessibility), "its own secondary is one of its buttons")
    }

    @Test("It writes nothing for the app's primary; the app's view writes its own")
    func logs() {
        let log = ComponentLog()
        _ = Stage(ActionBar(secondary: BarAction(String("Save"), isEnabled: false) {}) { Self.probe }.log(log.log))
        #expect(log.written == [Written(.debug, "disabledShown kind=secondary hasReason=false")])
    }

    @Test("Leading actions and a summary sit beside the app's primary as beside the bar's own")
    func withLeading() {
        let bar = ActionBar(leading: [BarAction(String("Chat"), systemImage: "bubble.left") {}]) {
            Self.probe
        } summary: {
            Text(verbatim: "₹499")
        }
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 390))
        #expect(applied.contains(ActionBarLook.leadingAccessibility))
        #expect(applied.contains(ActionBarLook.summaryAccessibility))
    }

    /// The two buttons shared the row at every size, so at the largest sizes on a phone a word longer than half the
    /// row, such as "Location", broke across lines, a few letters a line, and the bar grew taller than the screen.
    @Test("At accessibility sizes each button takes a row of its own, across the bar, the primary under the secondary")
    func stacksButtons() throws {
        let bar = ActionBar(secondary: BarAction(String("Share Live Location")) {}) { Self.probe }
            .frame(width: 390)
            .dynamicTypeSize(.accessibility3)
        let pixels = try ComponentDirection.draw(bar, in: .solid, direction: .leftToRight)
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.shows(ComponentDirection.red, column: column, row: row) }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        #expect(first > 0 && first == pixels.width - 1 - last, "across the bar, inside its padding: \(first)...\(last)")
        #expect(last - first > pixels.width / 2, "the bar's width, not a share of it")
        let top = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(top > pixels.height / 2, "under the secondary: \(top) of \(pixels.height)")
    }
}
