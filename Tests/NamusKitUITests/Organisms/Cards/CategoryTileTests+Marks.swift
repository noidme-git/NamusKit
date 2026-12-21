import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A category tile with the app's badge, such as "NEW", and one that's unavailable now: dimmed, "Unavailable" under its
/// title, and still a button people reach and tap.
@MainActor
struct CategoryTileMarkTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = CategoryTileLook

    @Test("VoiceOver reads the title, then the badge's words, then Unavailable where it is, as the tile's value")
    func value() {
        let new = Text(verbatim: "NEW")
        #expect(Look.accessibility(isSelected: false).value == nil)
        #expect(AccessibilityWords(Look.accessibility(isSelected: false, badge: new)).value == "NEW")
        #expect(AccessibilityWords(Look.accessibility(isSelected: false, isAvailable: false)).value == "Unavailable")
        let both = Look.accessibility(isSelected: true, badge: new, isAvailable: false)
        #expect(AccessibilityWords(both).value == "NEW, Unavailable")
        #expect(both.traits == .isSelected)
        #expect(both.label == .own, "Voice Control answers to the title")
    }

    @Test("Drawn with a badge and unavailable, it applies that value, and skips the badge and the word it draws")
    func applied() {
        let tile = CategoryTile(
            String("Fresh"),
            image: ImageReference(id: "fresh"),
            badge: Text(verbatim: "NEW"),
            isAvailable: false
        ) {}
        let values = AppliedAccessibilityReading.values(in: tile.frame(width: 120))
        let expected = Look.accessibility(isSelected: false, badge: Text(verbatim: "NEW"), isAvailable: false)
        #expect(values.contains(expected))
        #expect(values.filter { $0 == .hidden }.count >= 3, "the picture, the badge and the word under the title")
    }

    @Test(
        "The badge sits over the picture's leading corner, above the title, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func badgeCorner(family: Theme.Family, direction: LayoutDirection) throws {
        let tile = CategoryTile(
            ComponentDirection.probe(ComponentDirection.red),
            image: nil,
            badge: ComponentDirection.probe(ComponentDirection.blue, squares: 1)
        ) {}
        .frame(width: 140)
        let pixels = try ComponentDirection.draw(tile, in: family, direction: direction)
        let badge = try #require(pixels.rows(showing: ComponentDirection.blue).last)
        let title = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(badge < title, "\(family), \(direction)")
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: tile,
            family: family,
            direction: direction
        )
    }

    @Test("Unavailable, its title is dimmed and Unavailable is written under it", arguments: Theme.Family.allCases)
    func unavailable(family: Theme.Family) throws {
        func tile(isAvailable: Bool) -> some View {
            CategoryTile(ComponentDirection.probe(ComponentDirection.red), image: nil, isAvailable: isAvailable) {}
                .frame(width: 140)
        }
        let available = try ComponentDirection.draw(tile(isAvailable: true), in: family, direction: .leftToRight)
        let unavailable = try ComponentDirection.draw(tile(isAvailable: false), in: family, direction: .leftToRight)
        // Over a card with no fill of its own, the dimmed title keeps its hue, so its strength is what shows.
        #expect(Self.strongest(ComponentDirection.red, in: available) == 255)
        #expect(Self.strongest(ComponentDirection.red, in: unavailable) < 255, "\(family): the title is dimmed")
        #expect(unavailable.height > available.height, "\(family): a line under the title")
    }

    /// How opaque the strongest pixel of `colour`'s hue is in `pixels`, from 0 to 255; 0 where none has its hue.
    static func strongest(_ colour: SRGBColor, in pixels: Pixels) -> Int {
        var strongest = 0
        for row in 0..<pixels.height {
            for column in 0..<pixels.width {
                let pixel = pixels.colour(column: column, row: row)
                if pixel.colour.isClose(to: colour) {
                    strongest = max(strongest, Int(pixel.alpha))
                }
            }
        }
        return strongest
    }

    @Test("A tap writes whether the tile was available, never its title, then runs the app's action")
    func tap() {
        let log = ComponentLog()
        var opened = 0
        Look.open(isAvailable: true, events: CategoryTileEvents(log: log.log)) { opened += 1 }
        Look.open(isAvailable: false, events: CategoryTileEvents(log: log.log)) { opened += 1 }
        #expect(opened == 2, "an unavailable tile still takes its tap")
        #expect(log.written == [Written(.info, "opened isAvailable=true"), Written(.info, "opened isAvailable=false")])
    }

    @Test(
        "Unavailable and badged, it stays inside a narrow screen in each script, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            CategoryTile(String(sample.title), image: nil, badge: Text(sample.label), isAvailable: false) {}
                .frame(width: 140),
            textSize: textSize,
            locale: sample.nativeDigits
        )
    }

    @Test("The gallery shows a badged tile and an unavailable one")
    func sample() {
        #expect(DisplaySample.allCases.contains(.categoryTileMarked))
    }
}
