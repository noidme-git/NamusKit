import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct VariantPickerTests {
    typealias Written = LogCoverageTests.Written

    /// A shirt's colours, the second out of stock.
    static let colour = VariantDimension(
        id: "colour",
        title: Text(verbatim: "Colour"),
        options: [
            .init(id: "navy", name: Text(verbatim: "Navy"), swatch: .color(.blue)),
            .init(id: "olive", name: Text(verbatim: "Olive"), swatch: .color(.green), stock: .outOfStock)
        ]
    )

    /// A shirt's sizes, with a size chart; the last has two left.
    static let size = VariantDimension(
        id: "size",
        title: Text(verbatim: "Size"),
        options: [
            .init(id: "s", name: Text(verbatim: "S")),
            .init(id: "m", name: Text(verbatim: "M")),
            .init(id: "l", name: Text(verbatim: "L"), stock: .limited(remaining: 2))
        ],
        offersSizeChart: true
    )

    /// A gift wrap people may leave out.
    static let wrap = VariantDimension(
        id: "wrap",
        title: Text(verbatim: "Gift wrap"),
        options: [.init(id: "plain", name: Text(verbatim: "Plain"))],
        isRequired: false
    )

    @Test("A dimension whose every option has a swatch is chosen as swatches; any other, as chips")
    func styles() {
        #expect(VariantPickerLook.style(of: Self.colour) == .swatches)
        #expect(VariantPickerLook.style(of: Self.size) == .chips)
        var mixed = Self.colour
        mixed.options.append(.init(id: "print", name: Text(verbatim: "Print")))
        #expect(VariantPickerLook.style(of: mixed) == .chips, "one without a swatch has words alone")
        mixed.options = []
        #expect(VariantPickerLook.style(of: mixed) == .chips)
    }

    @Test("The missing dimensions are the required ones with nothing chosen, in order")
    func missing() {
        let dimensions = [Self.colour, Self.size, Self.wrap]
        #expect(VariantPickerLook.missing(in: dimensions, selection: [:]) == [0, 1])
        #expect(VariantPickerLook.missing(in: dimensions, selection: ["size": "m"]) == [0])
        #expect(VariantPickerLook.missing(in: dimensions, selection: ["size": "m", "colour": "navy"]).isEmpty)
        #expect(VariantPickerLook.missing(in: dimensions, selection: ["size": "xl"]) == [0, 1], "an option it lacks")
    }

    @Test("The chosen option's stock shows where few are left or it can't be had; plain stock shows nothing")
    func stockShown() {
        #expect(VariantPickerLook.stockShown(in: Self.size, chosen: "l") == .limited(remaining: 2))
        #expect(VariantPickerLook.stockShown(in: Self.size, chosen: "m") == nil)
        #expect(VariantPickerLook.stockShown(in: Self.colour, chosen: "olive") == .outOfStock)
        #expect(VariantPickerLook.stockShown(in: Self.size, chosen: nil) == nil)
    }

    @Test("Choosing sets the dimension's option and writes both by position; an unavailable one warns, clearing too")
    func choosing() {
        let log = ComponentLog()
        let events = VariantPickerEvents(log: log.log)
        let selection = HeldValue<[String: String]>([:])
        VariantPickerLook.choose("m", in: Self.size, at: 1, selection: selection.binding, events: events)
        VariantPickerLook.choose("olive", in: Self.colour, at: 0, selection: selection.binding, events: events)
        #expect(selection.value == ["size": "m", "colour": "olive"])
        VariantPickerLook.choose(nil, in: Self.size, at: 1, selection: selection.binding, events: events)
        #expect(selection.value == ["colour": "olive"])
        #expect(log.written == [
            Written(.info, "chosen dimension=1 option=1"),
            Written(.info, "chosen dimension=0 option=1"),
            Written(.warning, "unavailableChosen dimension=0"),
            Written(.info, "cleared dimension=1")
        ])
        #expect(!log.written.contains { $0.message.contains("olive") || $0.message.contains("size") })
    }

    /// The app's action wasn't told which dimension's chart was asked for, so a product with two charts, such as a
    /// top's and a bottom's sizes, couldn't open the right one.
    @Test("Asking for a dimension's size chart gives the app that dimension, and writes it by position")
    func sizeChart() throws {
        let log = ComponentLog()
        let events = VariantPickerEvents(log: log.log)
        var opened: [String] = []
        let open = try #require(VariantPickerLook.sizeChart(of: Self.size, at: 1, events: events) { opened.append($0) })
        open()
        #expect(opened == ["size"])
        #expect(log.written == [Written(.info, "sizeChartTapped dimension=1")])
        let colourHasChart = VariantPickerLook.sizeChart(of: Self.colour, at: 0, events: events) { _ in } != nil
        #expect(!colourHasChart, "it has no chart")
        let opensNone = VariantPickerLook.sizeChart(of: Self.size, at: 1, events: events, open: nil) != nil
        #expect(!opensNone, "the app opens none")
    }

    /// The announcement and the warnings ran on every change of what's missing, so choosing one of two missing sizes
    /// announced "Choose the missing options" again and warned again for the one still missing.
    @Test("Only a dimension newly marked as missing is written and announced; choosing another is neither")
    func missingOnlyNew() {
        #expect(VariantPickerLook.newlyMissing([0, 1], after: []) == [0, 1])
        #expect(VariantPickerLook.newlyMissing([1], after: [0, 1]).isEmpty)
        #expect(VariantPickerLook.newlyMissing([0, 1], after: [1]) == [0], "cleared again, it's marked again")
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        func picker(_ selection: [String: String]) -> some View {
            VariantPicker([Self.colour, Self.size, Self.wrap], selection: .constant(selection), showsMissing: true)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .frame(width: 360)
                .log(log.log)
        }
        let stage = Stage(picker([:]))
        var own: [Written] {
            log.sink.entries.filter { $0.category == VariantPickerEvents.category }.map(Written.init)
        }
        #expect(own == [
            Written(.warning, "missingRequired dimension=0"),
            Written(.warning, "missingRequired dimension=1")
        ])
        #expect(heard.words == ["Choose the missing options"])
        stage.show(picker(["size": "m"]))
        #expect(own.count == 2, "colour is still marked: nothing new")
        #expect(heard.words.count == 1)
    }

    /// A colour that couldn't be had could be chosen, and a size couldn't: two rules for one picker.
    @Test("A size that can't be had is struck through, read as unavailable, and can be chosen, as a colour can")
    func unavailableChoosable() {
        var size = Self.size
        size.options[2].stock = .outOfStock
        let everyEnabled = VariantPickerLook.chipOptions(of: size).allSatisfy { $0.isEnabled }
        #expect(everyEnabled, "every size can be chosen")
        #expect(VariantPickerLook.unavailable(in: size) == ["l"])
        #expect(VariantPickerLook.unavailable(in: Self.size).isEmpty, "two left can be had")
        let drawn = AppliedAccessibilityReading.values(
            in: VariantPicker([size], selection: .constant([:])).frame(width: 360)
        )
        let unavailable = ChipGroupLook.chipAccessibility(isUnavailable: true)
        #expect(drawn.filter { $0 == unavailable }.count == 1)
        #expect(AccessibilityWords(unavailable).value == "Unavailable")
        #expect(ChipGroupLook.chipAccessibility(isUnavailable: false) == ViewAccessibility(), "an option to be had")
        let log = ComponentLog()
        let selection = HeldValue<[String: String]>([:])
        let events = VariantPickerEvents(log: log.log)
        VariantPickerLook.choose("l", in: size, at: 0, selection: selection.binding, events: events)
        #expect(selection.value == ["size": "l"])
        #expect(log.written.last == Written(.warning, "unavailableChosen dimension=0"))
    }

    @Test("Asked to show what's missing, it marks each, writes a warning for each and announces once")
    func showsMissing() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        func picker(showsMissing: Bool) -> some View {
            VariantPicker(
                [Self.colour, Self.size, Self.wrap],
                selection: .constant(["colour": "navy"]),
                showsMissing: showsMissing
            )
            .environment(\.announcer, Announcer { heard.announce($0) })
            .frame(width: 360)
            .log(log.log)
        }
        let stage = Stage(picker(showsMissing: false))
        stage.show(picker(showsMissing: true))
        stage.show(picker(showsMissing: true))
        let own = log.sink.entries.filter { $0.category == VariantPickerEvents.category }.map(Written.init)
        #expect(own == [Written(.warning, "missingRequired dimension=1")])
        #expect(heard.words == ["Choose the missing options"])
    }

    @Test("Its words are the kit's: Size chart, Choose one and the announcement")
    func words() {
        #expect(String(localized: VariantPickerLook.sizeChart) == "Size chart")
        #expect(String(localized: VariantPickerLook.chooseOne) == "Choose one")
        #expect(String(localized: VariantPickerLook.missingAnnouncement) == "Choose the missing options")
    }

    @Test(
        "Each dimension's title starts at the leading edge, as swatches and as chips, in every theme",
        arguments: [false, true], ComponentDirection.directions
    )
    func rightToLeft(swatches: Bool, direction: LayoutDirection) throws {
        var dimension = swatches ? Self.colour : Self.size
        dimension.title = ComponentDirection.probe(ComponentDirection.red)
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: VariantPicker([dimension], selection: .constant([:])).frame(width: 360),
                family: family,
                direction: direction
            )
        }
    }

    @Test("Its spacing comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(VariantPickerMetrics(VariantPickerTokens(), in: theme).spacing == theme.spacing.medium)
        #expect(VariantPickerMetrics(VariantPickerTokens(spacing: 10), in: theme).spacing
            == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
