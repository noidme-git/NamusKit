import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Its parts as people meet them: the heading's Clear, the chips' choice of one or several, the slider's values as
/// VoiceOver reads them and the one entry a move of it writes once it settles, and the ratings' rows.
extension FacetSectionTests {
    /// Every facet's Clear read "Clear", so in a sheet of facets VoiceOver couldn't say which one it cleared.
    @Test("Clear shows only while the facet has a choice, named with the facet, and Voice Control answers to Clear too")
    func clearNamesItsFacet() {
        func clears(_ selection: FilterSelection) -> [AccessibilityWords] {
            AppliedAccessibilityReading.values(in: FacetSection(Self.colour, selection: .constant(selection)))
                .map(AccessibilityWords.init)
                .filter { $0.label == "Clear Colour" }
        }
        #expect(clears(FilterSelection()).isEmpty, "no Clear while there's nothing to clear")
        var chosen = FilterSelection()
        chosen.set(.options(["red"]), for: Self.colour)
        let clear = clears(chosen)
        #expect(clear.count == 1)
        #expect(clear.first?.inputLabels == ["Clear", "Clear Colour"], "the words it shows first, then its name")
        let plain = SectionHeaderLook.actionAccessibility(title: Text(verbatim: "See all"), name: nil)
        #expect(plain.label == .own && plain.inputLabels.isEmpty, "an action named by its words reads as it shows")
    }

    /// The chips' choice of one or several was made in the view, out of reach of a test.
    @Test("An options facet's chips choose several at once where it allows them, else one, which another moves")
    func oneOrSeveral() throws {
        let colours = try #require(Self.optionsOf(Self.colour))
        let sizes = try #require(Self.optionsOf(Self.size))
        let selection = HeldValue(FilterSelection())
        let several = FacetSectionLook.optionSelection(selection.binding, facet: Self.colour, allowsMultiple: true)
        #expect(several.allowsMultiple)
        several.set("red", isOn: true, options: colours)
        several.set("blue", isOn: true, options: colours)
        #expect(selection.value.choice(for: Self.colour) == .options(["red", "blue"]))
        let one = FacetSectionLook.optionSelection(selection.binding, facet: Self.size, allowsMultiple: false)
        #expect(!one.allowsMultiple)
        one.set("s", isOn: true, options: sizes)
        one.set("m", isOn: true, options: sizes)
        #expect(selection.value.choice(for: Self.size) == .options(["m"]), "a second choice moves the first")
        #expect(FacetSectionLook.chosen(in: selection.value, facet: Self.colour) == ["red", "blue"])
        #expect(FacetSectionLook.chosen(in: selection.value, facet: Self.rating).isEmpty)
    }

    /// A rating's words sat beside its five stars at every size, squeezed into what was left of a narrow row.
    @Test(
        "A rating's words sit beside its stars, and under them at the accessibility sizes, so neither is squeezed",
        arguments: [DynamicTypeSize.large, .accessibility5]
    )
    func ratingRowAtLargestSizes(textSize: DynamicTypeSize) throws {
        func drawn(_ words: Text) throws -> Pixels {
            let row = FacetRatingRow(rating: 4, maximum: 5, words: words)
                .frame(width: ComponentScripts.narrowWidth, alignment: .leading)
                .environment(\.dynamicTypeSize, textSize)
            return try ComponentDirection.draw(row, in: .solid, direction: .leftToRight)
        }
        let words = try drawn(ComponentDirection.probe(ComponentDirection.red)).rows(showing: ComponentDirection.red)
        // The same row with its words drawn clear: what's left is the stars.
        let stars = try drawn(Text(verbatim: "■■■").foregroundStyle(Color.clear)).visibleRows
        let wordRows = try #require(words.first, "the words draw")...(words.last ?? 0)
        let starRows = try #require(stars.first, "the stars draw")...(stars.last ?? 0)
        if textSize.isAccessibilitySize {
            #expect(wordRows.lowerBound > starRows.upperBound, "under the stars: \(starRows), \(wordRows)")
        } else {
            #expect(starRows.overlaps(wordRows), "beside the stars: \(starRows), \(wordRows)")
        }
    }

    /// VoiceOver read the form shown over the track, "₹1,000", where every price elsewhere reads "1,000 Indian rupees".
    @Test(
        "VoiceOver reads a range's values in words: money with its currency's name, lengths with their units",
        arguments: [
            (FilterFacet.RangeFormat.number, 2_000.0, "en_US", "2,000"),
            (.currency(code: "INR"), 1_000, "en_IN", "1,000 Indian rupees"),
            (.currency(code: "INR"), 499.5, "en_IN", "499.50 Indian rupees"),
            (.currency(code: "USD"), 5, "en_US", "5 US dollars"),
            (.percent, 0.1, "en_US", "10%"),
            (.length(.centimeters, usage: .asProvided), 170, "en_US", "170 centimeters")
        ]
    )
    func spokenValues(format: FilterFacet.RangeFormat, value: Double, locale: String, spoken: String) {
        #expect(FacetValueStyle(format, reading: .spoken).locale(Locale(identifier: locale)).format(value) == spoken)
    }

    @Test("A range facet's thumbs read their values as every price is read, over a track that shows them as written")
    func spokenThumbs() {
        var chosen = FilterSelection()
        chosen.set(.range(1_000...2_000), for: Self.price)
        let applied = AppliedAccessibilityReading.values(in: FacetSection(Self.price, selection: .constant(chosen)))
        func thumb(_ thumb: RangeSliderThumb, at value: Double, reading: FacetValueStyle.Reading) -> ViewAccessibility {
            let format = FacetValueStyle(.currency(code: "INR"), reading: reading)
            let title = Text(verbatim: "Price")
            return RangeSliderLook.thumbAccessibility(thumb, title: title, value: value, format: format)
        }
        #expect(applied.contains(thumb(.lower, at: 1_000, reading: .spoken)))
        #expect(applied.contains(thumb(.upper, at: 2_000, reading: .spoken)))
        #expect(!applied.contains(thumb(.lower, at: 1_000, reading: .shown)), "never the form shown over the track")
    }

    /// A drag wrote `changed` for each step its finger crossed, as the choice changed under it.
    @Test("A range facet writes its change once a person's move settles, never for each step of a drag")
    func rangeChangedOnceSettled() throws {
        let log = ComponentLog()
        func section(upTo upper: Decimal) -> some View {
            var chosen = FilterSelection()
            chosen.set(.range(0...upper), for: Self.price)
            return FacetSection(Self.price, selection: .constant(chosen)).log(log.log)
        }
        let stage = Stage(section(upTo: 5_000))
        for upper in stride(from: 4_900, through: 4_000, by: -100) {
            stage.show(section(upTo: Decimal(upper)))
        }
        #expect(Self.sectionEntries(log).isEmpty, "ten steps of a drag write nothing")
        let selection = HeldValue(FilterSelection())
        let drawn = DrawnAccessibility(
            FacetSection(Self.price, selection: selection.binding).log(log.log).frame(width: 320)
        )
        try drawn.adjust(.decrement)
        #expect(Self.sectionEntries(log).isEmpty, "a step refused at the lower bound moves nothing")
        try drawn.adjust(.increment)
        #expect(selection.value.choice(for: Self.price) == .range(100...5_000))
        #expect(Self.sectionEntries(log) == [LogCoverageTests.Written(.debug, "changed facet=<redacted>")])
    }
}
